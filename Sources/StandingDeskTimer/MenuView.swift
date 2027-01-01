import SwiftUI
import AppKit

/// The panel under the menu bar: one large clock, one line, two buttons.
struct MenuView: View {
    @ObservedObject var engine: TimerEngine
    @ObservedObject var preferences: Preferences
    @ObservedObject var hold: BreakHold
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    static let size = NSSize(width: 284, height: 372)
    /// The window is larger, for the shadow.
    static let windowSize = NSSize(width: size.width + 2 * Glass.shadowRoom, height: size.height + 2 * Glass.shadowRoom)
    @State private var menuAnchor = MenuAnchor.Holder()
    private let menu: TimerMenu
    private var theme: Theme { .of(scheme) }
    private var away: Bool { engine.activeMode == .away }
    private var paused: Bool { !engine.isRunning }
    private var cardVisible: Bool { CardModel.visibleKind(for: engine) != nil }

    init(engine: TimerEngine, preferences: Preferences, hold: BreakHold? = nil, menu: TimerMenu? = nil) {
        self.engine = engine
        self.preferences = preferences
        self.hold = hold ?? BreakHold(engine: engine)
        self.menu = menu ?? TimerMenu(engine: engine, preferences: preferences)
    }

    var body: some View {
        Group {
            switch preferences.page {
            case .welcome:
                welcome
            case .setup:
                ReminderSetup(preferences: preferences, cardVisible: cardVisible)
            case .timer:
                timer.frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay(alignment: .topTrailing) { options.padding(.top, -7).padding(.trailing, -10) }
            }
        }
        .padding(18)
        .frame(width: Self.size.width, height: Self.size.height)
        .foregroundStyle(theme.ink)
        .modifier(Glass())
        .padding(Glass.shadowRoom)
    }

    private var welcome: some View {
        VStack(spacing: 6) {
            Spacer(minLength: 0)
            Badge(size: preferences.notice == nil ? 84 : 60)
            Spacer(minLength: 0)
            title("Move every \(engine.settings.work) minutes")
            Text("Stanza tells you one minute before, then starts a short break on your screen.")
                .font(.system(size: 13.5)).foregroundStyle(theme.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if let notice = preferences.notice { NoticeBar(notice: notice, preferences: preferences) }
            Button("Choose how it looks") { preferences.page = .setup }
                .buttonStyle(CalmButton(theme: theme, kind: .main, wide: true))
                .keyboardShortcut(.defaultAction)
            Button("Use defaults") { preferences.page = .timer }
                .buttonStyle(CalmButton(theme: theme, kind: .plain))
                .help("Continue without changing settings")
        }
    }

    private func title(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 20, weight: .semibold)).tracking(-0.3)
            .lineLimit(1).minimumScaleFactor(0.8)
            .accessibilityAddTraits(.isHeader)
    }

    private var total: Int { away ? engine.intervalSeconds : engine.deskSeconds }
    /// The card is up, or the time is over: the panel offers the same.
    private var asks: Bool { engine.breakIsNear }

    private var timer: some View {
        VStack(spacing: 0) {
            // Crossfade phase changes without animating each tick.
            ZStack { caption.id(engine.caption).transition(.opacity) }
                .animation(.easeInOut(duration: reduceMotion ? 0.1 : 0.16), value: engine.caption)
            Spacer(minLength: 4)
            RingClock(seconds: engine.currentSeconds, total: total, onBreak: away, theme: theme, size: ringSize, paused: paused,
                      words: paused ? "" : engine.ringWords)
            Spacer(minLength: 4)
            detail
            if let notice = preferences.notice { NoticeBar(notice: notice, preferences: preferences).padding(.bottom, 8) }
            toolbar
        }
    }

    private var ringSize: CGFloat {
        if preferences.notice != nil { return asks ? 100 : 136 }
        return asks ? 146 : 183
    }

    /// One quiet line above the clock. It gets louder only when it asks for something.
    private var caption: some View {
        let loud = (engine.isOvertime || asks) && !paused
        return HStack(spacing: 5) {
            if !paused && away && engine.isLongBreak && !engine.isOvertime { TomatoMark(size: 13) }
            if !paused && !away && !loud && engine.rhythmCaption != nil { engine.posture.icon.image(side: 13) }
            Text(clockCaption)
            if !paused && !away && !loud && engine.rhythm.nextBreakIsLong { TomatoMark(size: 13) }
        }
        .font(.system(size: loud ? 17 : 13, weight: loud ? .semibold : .medium))
        .foregroundStyle(loud ? theme.ink : theme.muted).lineLimit(1)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .frame(height: 22)
        .padding(.horizontal, 24)
    }

    private var clockCaption: String {
        // The line under the clock already says which posture comes next.
        if !paused && away && engine.isOvertime && engine.pendingPosture != nil { return "Break complete" }
        if paused || engine.isOvertime || asks { return engine.caption }
        if away { return TimerEngine.until(engine.isLongBreak ? "Long break" : "Break", engine.deadline) }
        // The ring says what the time counts to. Here is when that is.
        if engine.snoozed { return TimerEngine.until("Snoozed", engine.deadline) }
        if let rhythmLabel = engine.rhythmCaption { return TimerEngine.until(rhythmLabel, engine.deadline) }
        return TimerEngine.until(engine.rhythm.nextBreakIsLong ? "Long break" : "Break", engine.deadline, "at")
    }

    /// The line between the clock and the buttons. Without it the clock stands in the middle.
    @ViewBuilder private var detail: some View {
        if away, !paused, let pending = engine.pendingPosture {
            line(NextPosture(target: pending, skipped: engine.skipNextSwitch, ink: theme.ink, onToggle: engine.toggleSkipNextSwitch))
        } else if away, !paused, engine.isOvertime {
            line(Text("Finished " + TimerEngine.ago(engine.currentSeconds)))
        } else if !away, engine.pauseReason == .meeting {
            line(Text("Goes on when the call ends"))
        }
    }

    @ViewBuilder private func line<Words: View>(_ words: Words) -> some View {
        words.font(.system(size: 14)).foregroundStyle(theme.muted).frame(minHeight: 24)
        Spacer(minLength: 4)
    }

    private var toolbar: some View {
        let quiet = CalmButton(theme: theme, wide: true)
        let main = CalmButton(theme: theme, kind: .main, wide: true)
        return VStack(spacing: 8) {
            if paused {
                resumeAction.buttonStyle(main)
            } else if asks {
                HStack(spacing: 8) {
                    breakAction.buttonStyle(main)
                    if engine.reminderDismissed {
                        Button("Restart", action: engine.restartTimer).buttonStyle(quiet)
                            .help("Start a new \(engine.settings.work)-minute session")
                    }
                }
                SnoozeLabel(hold: hold, color: theme.muted, size: 12, alignment: .center)
                SnoozePills(hold: hold, minutes: engine.settings.snoozes, ink: theme.ink)
            } else if away && engine.isOvertime {
                Button("Back to desk") { engine.backToDesk() }.buttonStyle(main).help("Back to desk (⌘1)")
            } else if away {
                HStack(spacing: 8) {
                    HoldButton(hold: hold, ink: theme.ink, width: nil, height: 36)
                    if engine.canUndoBreak {
                        Button("Undo", action: engine.undoBreak).buttonStyle(quiet)
                            .accessibilityLabel("Undo break").help("Go back to the countdown from before (⌘Z)")
                    }
                }
            } else {
                HStack(spacing: 8) {
                    breakAction.buttonStyle(quiet)
                    Button("Pause") { engine.pause() }.buttonStyle(quiet).help("Pause (⌘P)")
                }
            }
        }
    }

    private var options: some View {
        Button {
            menuAnchor.open(menu.options())
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.muted)
                .frame(width: 40, height: 36).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(MenuAnchor(holder: menuAnchor))
        .accessibilityLabel("More actions and settings").help("More actions and settings")
    }

    private var resumeAction: some View {
        let meeting = engine.pauseReason == .meeting
        return Button(meeting ? "Resume now" : "Resume", action: engine.start)
            .help(meeting ? "Resume for this call only (⌘1)" : "Resume (⌘1)")
            .accessibilityHint(meeting ? "Overrides this call only. Future meetings still pause." : "Resumes the countdown")
    }

    private var breakAction: some View {
        Button("Start break", action: engine.takeBreak)
            .help("Start a break (⌘1). You can then change its length.")
    }
}

/// Tells where the ⋯ menu opens, also when VoiceOver presses the button.
private struct MenuAnchor: NSViewRepresentable {
    final class Holder {
        weak var view: NSView?
        func open(_ menu: NSMenu) {
            guard let view else { return }
            menu.popUp(positioning: nil, at: NSPoint(x: 4, y: view.isFlipped ? view.bounds.height : 0), in: view)
        }
    }
    let holder: Holder

    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ view: NSView, context: Context) { holder.view = view }
}

/// A short message with a way to close it, in the panel and in the settings.
struct NoticeBar: View {
    let notice: Preferences.Notice
    @ObservedObject var preferences: Preferences
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let theme = Theme.of(scheme)
        HStack(spacing: 8) {
            switch notice {
            case .message(let text):
                Text(text).fixedSize(horizontal: false, vertical: true)
            case .login:
                Text("Login needs approval.")
                Button("Open Login Items", action: preferences.openLoginItems)
                    .buttonStyle(.plain).fontWeight(.semibold).underline()
            }
            Spacer(minLength: 0)
            Button { preferences.notice = nil } label: {
                Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).frame(width: 24, height: 24).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("Close notice").help("Close notice")
        }
        .font(.system(size: 12)).foregroundStyle(theme.ink)
        .padding(.leading, 12).padding(.trailing, 4).padding(.vertical, 3)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.quiet))
    }
}

/// Keep setup choices local until Get started. Back and Escape discard the draft.
private struct ReminderSetup: View {
    @ObservedObject var preferences: Preferences
    let cardVisible: Bool
    @Environment(\.colorScheme) private var scheme
    @State private var corner: Bool
    @State private var login: Bool
    private var theme: Theme { .of(scheme) }

    init(preferences: Preferences, cardVisible: Bool) {
        self.preferences = preferences
        self.cardVisible = cardVisible
        _corner = State(initialValue: preferences.corner)
        _login = State(initialValue: preferences.login)
    }

    var body: some View {
        VStack(spacing: 0) {
            Text("How should a break look?")
                .font(.system(size: 18, weight: .semibold)).tracking(-0.3)
                .accessibilityAddTraits(.isHeader)
            Text("You can change this later in Settings.")
                .font(.system(size: 13)).foregroundStyle(theme.muted).padding(.top, 3)
            Spacer(minLength: 0)
            StyleChoice(corner: $corner)
            Spacer(minLength: 0)
            Toggle("Open Stanza when you log in", isOn: $login).toggleStyle(.checkbox).font(.system(size: 13))
            Spacer(minLength: 0)
            Button("Get started") {
                preferences.chooseCorner(corner, cardVisible: cardVisible)
                if login != preferences.login { preferences.toggleLogin() }
                preferences.page = .timer
            }
            .buttonStyle(CalmButton(theme: theme, kind: .main, wide: true))
            .keyboardShortcut(.defaultAction)
            .padding(.bottom, 4)
            Button("Back") { preferences.page = .welcome }
                .buttonStyle(CalmButton(theme: theme, kind: .plain))
        }
    }
}

/// Two small pictures: what covers your screen and what does not.
struct StyleChoice: View {
    @Binding var corner: Bool
    var height: CGFloat = 70
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 10) {
            choice(compact: false)
            choice(compact: true)
        }
    }

    private func choice(compact: Bool) -> some View {
        let theme = Theme.of(scheme)
        let selected = corner == compact
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return Button { corner = compact } label: {
            VStack(spacing: 8) {
                picture(compact: compact).frame(height: height)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .accessibilityHidden(true)
                VStack(spacing: 1) {
                    Text(compact ? "Small card" : "Whole screen").font(.system(size: 13, weight: .semibold))
                    Text(compact ? "In the corner" : "The break covers it").font(.system(size: 11.5)).foregroundStyle(theme.muted)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
            }
            .padding(9).frame(maxWidth: .infinity)
            .background(shape.fill(selected ? theme.quiet : .clear))
            .overlay(shape.strokeBorder(selected ? AnyShapeStyle(Theme.warm) : AnyShapeStyle(theme.line), lineWidth: selected ? 2 : 1))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func picture(compact: Bool) -> some View {
        GeometryReader { box in
            let w = box.size.width, h = box.size.height
            if compact {
                LinearGradient(colors: [Color(hex: 0x9DB7D9), Color(hex: 0x6F86B5)], startPoint: .top, endPoint: .bottom)
                RoundedRectangle(cornerRadius: 3).fill(.white.opacity(0.55)).frame(width: w * 0.5, height: h * 0.5)
                    .position(x: w * 0.36, y: h * 0.56)
                HStack(spacing: 3) {
                    RoundedRectangle(cornerRadius: 2).fill(Theme.warm).frame(width: 8, height: 8)
                    Capsule().fill(.white.opacity(0.9)).frame(width: 16, height: 3)
                }
                .padding(4).background(RoundedRectangle(cornerRadius: 4).fill(Color(hex: 0x22222C)))
                .position(x: w - 24, y: 13)
            } else {
                Dusk()
                VStack(spacing: 4) {
                    Capsule().fill(.white).frame(width: w * 0.2, height: 7)
                    Capsule().fill(Dusk().accent).frame(width: w * 0.42, height: 2)
                    Capsule().fill(.white.opacity(0.5)).frame(width: w * 0.3, height: 2.5).padding(.top, 3)
                }
                .position(x: w / 2, y: h * 0.5)
            }
        }
    }
}
