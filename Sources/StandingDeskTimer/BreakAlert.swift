import AppKit
import Combine
import SwiftUI

/// A nonactivating reminder or break timer, with a click-through dim behind it.
final class BreakAlertController {
    private let engine: TimerEngine
    private let preferences: Preferences
    private var panel: NSPanel?
    private var backdrops: [NSWindow] = []
    private let model = CardModel()
    private var watcher: AnyCancellable?
    private var isShown = false

    static let cardSize = NSSize(width: 520, height: 228)
    static let compactSize = NSSize(width: 344, height: 192)
    private static let shadowInset: CGFloat = 24
    private var size: NSSize {
        let card = model.compact ? Self.compactSize : Self.cardSize
        return NSSize(width: card.width + 2 * Self.shadowInset, height: card.height + 2 * Self.shadowInset)
    }
    private var dimLevel: CGFloat { model.kind == .onBreak ? 0.16 : 0.22 }

    init(engine: TimerEngine, preferences: Preferences) {
        self.preferences = preferences
        self.engine = engine
        // Follow every change, whoever made it: hotkey, Stream Deck, panel,
        // sleep or wake. @Published fires in willSet, so read on the next turn.
        watcher = engine.objectWillChange.receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.sync() }
        sync()
    }

    private var wanted: CardModel.Kind? {
        switch engine.state {
        case .away: return engine.breakHidden ? nil : .onBreak
        case .desk: return engine.reminderVisible ? .reminder : nil
        case .paused: return nil
        }
    }

    private func sync() {
        guard let kind = wanted else { return close() }
        if model.posture != engine.posture { model.posture = engine.posture }
        if !isShown {
            model.compact = preferences.corner
            model.show(kind, seconds: engine.currentSeconds)
            present()
        } else if model.kind != kind {
            model.show(kind, seconds: engine.currentSeconds)
            fade(cardTo: 1, dimTo: dimLevel, duration: 0.40)
        } else if kind == .onBreak, model.seconds != engine.currentSeconds {
            model.seconds = engine.currentSeconds
        }
    }

    private func present() {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        panel.setContentSize(size)
        isShown = true

        // The screen under the mouse is the one you are looking at.
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            let point = model.compact
                ? NSPoint(x: visible.maxX - size.width + Self.shadowInset - 16,
                          y: visible.maxY - size.height + Self.shadowInset - 16)
                : NSPoint(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2)
            panel.setFrameOrigin(point)
        }
        panel.ignoresMouseEvents = true
        let frames = model.compact ? [] : NSScreen.screens.map(\.frame)
        if backdrops.map(\.frame) != frames {
            backdrops.forEach { $0.orderOut(nil) }
            backdrops = model.compact ? [] : NSScreen.screens.map(Self.makeBackdrop)
            for backdrop in backdrops {
                backdrop.orderFrontRegardless()
            }
        }
        panel.contentView?.layoutSubtreeIfNeeded()
        // Ordering the panel without making it key leaves typing in the current app.
        panel.orderFrontRegardless()
        fade(cardTo: 1, dimTo: dimLevel, duration: 0.62)
        // Don't intercept clicks intended for the application underneath on arrival.
        DispatchQueue.main.asyncAfter(deadline: .now() + (reduceMotion ? 0.08 : 0.26)) { [weak self] in
            guard let self, self.isShown, self.panel === panel else { return }
            panel.ignoresMouseEvents = false
        }
    }

    private func close() {
        guard isShown, let panel else { return }
        isShown = false
        panel.ignoresMouseEvents = true
        fade(cardTo: 0, dimTo: 0, duration: 0.36) { [weak self] in
            guard let self, !self.isShown, self.panel === panel else { return }
            panel.orderOut(nil)
            panel.contentView = nil
            self.panel = nil
            self.backdrops.forEach { $0.orderOut(nil) }
            self.backdrops.removeAll()
        }
    }

    private var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    // Commit once. Each screen's compositor can then sample the same curve at
    // its own refresh rate, even when the main run loop is busy.
    private func fade(cardTo cardAlpha: CGFloat, dimTo dimAlpha: CGFloat, duration: TimeInterval,
                      completion: (() -> Void)? = nil) {
        let duration = reduceMotion ? 0.16 : duration
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock(completion)
        func animate(_ window: NSWindow, to target: CGFloat, over seconds: TimeInterval) {
            guard let view = window.contentView, let layer = view.layer else { return }
            // Reverse in flight from the image on screen, not the last target.
            let start = layer.presentation()?.opacity ?? layer.opacity
            view.alphaValue = target
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = start
            fade.toValue = target
            fade.duration = seconds
            // The default cadence can be lower than an external display's refresh rate.
            if let fps = window.screen?.maximumFramesPerSecond, fps > 60 {
                fade.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: Float(fps), preferred: Float(fps))
            }
            fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            layer.add(fade, forKey: "opacity")
        }
        // Let the card come into focus just ahead of the surrounding dim.
        if let panel { animate(panel, to: cardAlpha, over: min(duration, 0.48)) }
        for backdrop in backdrops { animate(backdrop, to: dimAlpha, over: duration) }
        CATransaction.commit()
    }

    /// Black, click-through, never key: typing still reaches the app below.
    private static func makeBackdrop(for screen: NSScreen) -> NSWindow {
        let w = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        w.setFrame(screen.frame, display: false)
        w.animationBehavior = .none
        w.backgroundColor = .clear
        let shade = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        shade.wantsLayer = true
        shade.layer?.backgroundColor = NSColor.black.cgColor
        shade.alphaValue = 0
        w.contentView = shade
        w.isOpaque = false
        w.hasShadow = false
        w.ignoresMouseEvents = true
        w.isReleasedWhenClosed = false
        // Over app windows, under the card (.statusBar) and the menu bar.
        w.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue - 1)
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        w.sharingType = .none
        return w
    }

    private func makePanel() -> NSPanel {
        let panel = CardPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.animationBehavior = .none
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.backgroundColor = .clear
        panel.isOpaque = false
        // The system shadow leaves a dark outline as the content fades out.
        // Include the shadow in the animated surface instead.
        panel.hasShadow = false
        // Shows over full-screen apps and on every Space.
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]

        let host = FirstClickHostingView(rootView: BreakCardView(
            model: model,
            onBreak: { [weak self] in
                guard let self, self.engine.isBreakDue else { return }
                self.engine.takeBreak()
            },
            onPosture: { [weak self] in
                guard let self, self.engine.isBreakDue else { return }
                self.engine.setPosture(self.engine.opposite)
            },
            onSnooze: { [weak self] minutes in self?.engine.snooze(minutes: minutes) },
            onBack: { [weak self] in self?.engine.backToDesk() },
            onClose: { [weak self] in self?.engine.dismiss() }
        )
        .shadow(color: .black.opacity(0.24), radius: 10, y: 5)
        .padding(Self.shadowInset))
        host.frame = NSRect(origin: .zero, size: size)
        host.wantsLayer = true
        // Composite the moving scene and its poster together during window fades.
        host.layer?.allowsGroupOpacity = true
        host.alphaValue = 0
        panel.contentView = host
        return panel
    }
}

/// What the card shows. A copy of the engine's values, so the card keeps its
/// last picture while it fades out.
final class CardModel: ObservableObject {
    enum Kind { case reminder, onBreak }
    @Published private(set) var kind: Kind = .reminder
    @Published var compact = false
    @Published var posture: Posture = .sitting
    @Published var seconds = 0
    @Published var pickingSnooze = false

    func show(_ kind: Kind, seconds: Int) {
        pickingSnooze = false
        self.kind = kind
        self.seconds = seconds
    }
}

final class CardPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// The card never becomes key, so its buttons must react to the first click
/// instead of spending it on focusing the window.
final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

struct BreakCardView: View {
    @ObservedObject var model: CardModel
    let onBreak: () -> Void
    let onPosture: () -> Void
    let onSnooze: (_ minutes: Int) -> Void
    let onBack: () -> Void
    let onClose: () -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hoveringSnooze = false
    private static let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)

    private var theme: Theme { model.compact ? .of(scheme) : .dark }
    private var size: NSSize { model.compact ? BreakAlertController.compactSize : BreakAlertController.cardSize }
    private var onABreak: Bool { model.kind == .onBreak }
    private var complete: Bool { onABreak && model.seconds <= 0 }

    private var headline: String {
        complete ? "Break complete" : onABreak ? "On a break" : "Time to move"
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if !model.compact {
                MeadowBackground(complete: complete)
            }
            ZStack(alignment: .topLeading) {
                Group {
                    if model.compact {
                        compactContent.padding(.leading, 22).padding(.top, 18)
                    } else {
                        meadowContent
                    }
                }
                .id(headline)
                .transition(swap)
            }
            .animation(.default, value: headline)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .foregroundStyle(theme.text)
        .background(theme.background)
        .overlay(alignment: .topTrailing) { closeButton }
        .clipShape(Self.shape)
        .overlay(Self.shape.strokeBorder(theme.border, lineWidth: 1).allowsHitTesting(false))
    }

    // Let outgoing text clear before its replacement becomes legible.
    private var swap: AnyTransition {
        .asymmetric(insertion: .opacity.animation(.easeOut(duration: reduceMotion ? 0.08 : 0.17)
                        .delay(reduceMotion ? 0.04 : 0.09)),
                    removal: .opacity.animation(.easeIn(duration: reduceMotion ? 0.05 : 0.11)))
    }

    private var walkButton: some View {
        Button(action: onBreak) {
            HStack(spacing: 6) { PostureIcon.away.panelImage; Text("Take a walk") }
        }
    }

    private var postureButton: some View {
        Button(action: onPosture) {
            HStack(spacing: 6) {
                (model.posture == .sitting ? PostureIcon.standing : .sitting).panelImage
                Text(model.posture == .sitting ? "Stand instead" : "Sit down")
            }
        }
    }

    private var meadowContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text(headline)
                    .font(.system(size: 35, weight: .bold, design: .rounded))
                    .tracking(-1.1)
                    .accessibilityAddTraits(.isHeader)
                if complete {
                    Text("Finished " + TimerEngine.ago(model.seconds))
                } else if onABreak {
                    Text(TimerEngine.clock(model.seconds))
                        .font(.system(size: 44, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .accessibilityLabel(TimerEngine.spokenTime(model.seconds))
                } else {
                    Text(model.pickingSnooze ? "Remind me again in…" : "Take five minutes to stretch your legs.")
                        .id(model.pickingSnooze)
                        .transition(swap)
                }
            }
            .font(.system(size: 15, weight: .medium))
            .shadow(color: Color(hex: 0x002F37).opacity(0.6), radius: 4, y: 1)
            .padding(.leading, 11)
            .padding(.top, 9)
            Spacer(minLength: 0)
            HStack(spacing: 0) {
                if complete {
                    Label("Move the mouse or type to restart.", systemImage: "keyboard")
                        .font(.system(size: 15, weight: .medium))
                        .frame(maxWidth: .infinity)
                } else if onABreak {
                    Button("Back to desk", action: onBack).buttonStyle(GlassButton(.primary))
                    Button("Hide timer", action: onClose).buttonStyle(GlassButton(.secondary))
                } else {
                    reminderActions
                }
            }
            .frame(height: 44)
            .padding(9)
            .background(GlassSurface())
        }
        .foregroundStyle(.white)
        .padding(15)
        .frame(width: size.width, height: size.height)
        .animation(.easeInOut(duration: reduceMotion ? 0.1 : 0.22), value: model.pickingSnooze)
    }

    // The right-hand button stays put. A second click in place cancels.
    @ViewBuilder private var reminderActions: some View {
        let open = model.pickingSnooze
        ZStack {
            if open {
                HStack(spacing: 6) {
                    ForEach(TimerEngine.snoozeMinutes, id: \.self) { minutes in
                        Button { onSnooze(minutes) } label: {
                            HStack(spacing: 7) {
                                SnoozeDial(minutes: minutes)
                                HStack(alignment: .firstTextBaseline, spacing: 3) {
                                    Text("\(minutes)").font(.system(size: 17, weight: .semibold, design: .rounded))
                                    Text("min").font(.system(size: 12, weight: .medium))
                                }
                            }
                        }
                        .buttonStyle(GlassButton(.duration))
                        .accessibilityLabel("Snooze for \(minutes) minutes")
                    }
                }
                .transition(swap)
            } else {
                HStack(spacing: 0) {
                    walkButton.buttonStyle(GlassButton(.primary))
                    postureButton.buttonStyle(GlassButton(.secondary))
                }
                .transition(swap)
            }
        }
        .padding(.trailing, 8)
        Rectangle().fill(.white.opacity(0.32)).frame(width: 1, height: 24)
        Button { model.pickingSnooze.toggle() } label: {
            HStack(spacing: 6) {
                Image(systemName: open ? "chevron.left" : "clock")
                Text(open ? "Cancel" : "Snooze")
                if !open {
                    Image(systemName: "chevron.up").font(.system(size: 10, weight: .semibold))
                }
            }
            .font(.system(size: 13, weight: .medium))
            .id(open)
            .transition(swap)
        }
        .buttonStyle(GlassButton(.secondary))
        .frame(width: 116)
        .padding(.leading, 5)
        .accessibilityLabel(open ? "Cancel snooze" : "Show snooze choices")
    }

    private var compactContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(headline)
                .font(.system(size: 27, weight: .semibold, design: .rounded))
                .accessibilityAddTraits(.isHeader)
            if complete {
                Text("Finished " + TimerEngine.ago(model.seconds))
                    .font(.system(size: 14)).foregroundStyle(theme.secondary)
                    .padding(.top, 5)
                Label("Move the mouse or type to restart.", systemImage: "keyboard")
                    .font(.system(size: 14, weight: .medium))
                    .padding(.top, 30)
            } else if onABreak {
                Text(TimerEngine.clock(model.seconds))
                    .font(.system(size: 42, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .accessibilityLabel(TimerEngine.spokenTime(model.seconds))
                    .padding(.top, 2)
                HStack(spacing: 10) {
                    Button("Back to desk", action: onBack)
                        .buttonStyle(CardButton(theme: theme, loud: true))
                    Button("Hide timer", action: onClose)
                        .buttonStyle(CardButton(theme: theme, loud: false))
                }
                .padding(.top, 18)
            } else {
                Text(model.posture == .sitting ? "Walk for 5 minutes or switch to standing."
                     : "Walk for 5 minutes or switch to sitting.")
                    .font(.system(size: 14)).foregroundStyle(theme.secondary)
                    .padding(.top, 4)
                HStack(spacing: 8) {
                    walkButton.buttonStyle(CardButton(theme: theme, loud: true))
                    postureButton.buttonStyle(CardButton(theme: theme, loud: false))
                }
                .padding(.top, 20)
                snooze.padding(.top, 9)
            }
        }
        .frame(width: 300, alignment: .leading)
    }

    private var snooze: some View {
        let open = model.pickingSnooze
        return HStack(spacing: 10) {
            // Keep the disclosure in place so a double-click can only close it.
            Button { model.pickingSnooze.toggle() } label: {
                HStack(spacing: 5) {
                    Image(systemName: "clock")
                    Text("Snooze")
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .rotationEffect(.degrees(open ? 90 : 0))
                        .transaction { if reduceMotion { $0.animation = nil } }
                }
                .foregroundStyle(open || hoveringSnooze ? theme.text : theme.secondary)
                .frame(height: 32)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hoveringSnooze = $0 }
            .accessibilityLabel(open ? "Hide snooze choices" : "Show snooze choices")
            if open {
                HStack(spacing: 5) {
                    ForEach(TimerEngine.snoozeMinutes, id: \.self) { minutes in
                        Button { onSnooze(minutes) } label: {
                            Text("\(minutes) min")
                                .frame(width: 54, height: 28)
                        }
                        .accessibilityLabel("Snooze for \(minutes) minutes")
                    }
                }
                .buttonStyle(PanelButton(theme: theme, loud: false))
                .transition(.opacity)
            }
        }
        .font(.system(size: 13, weight: .medium))
        .animation(.easeInOut(duration: reduceMotion ? 0.1 : 0.18), value: open)
    }

    private var closeButton: some View {
        Button(action: onClose) {
            Image(systemName: "xmark")
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(theme.text)
                .frame(width: 26, height: 26)
                .background(Circle().fill(model.compact ? theme.background : Color(hex: 0x122E2B).opacity(0.46)))
                .overlay(Circle().strokeBorder(.white.opacity(model.compact ? 0 : 0.28)))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(4)
        .accessibilityLabel(onABreak ? "Hide break timer" : "Dismiss reminder")
        .help(onABreak ? "Hide. The break goes on in the menu bar." : "Dismiss")
    }
}

private struct CardButton: ButtonStyle {
    let theme: Theme
    let loud: Bool
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = Capsule()
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .foregroundColor(loud ? theme.actionText : theme.text)
            .padding(.horizontal, 14)
            .frame(height: 40)
            .background(shape.fill(loud ? theme.action : theme.quietFill))
            .overlay(shape.fill((loud ? theme.actionText : theme.text).opacity(hovered ? 0.10 : 0)))
            .overlay(shape.strokeBorder(contrast == .increased ? theme.secondary : .clear))
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .opacity(configuration.isPressed ? 0.84 : 1)
            .animation(.easeOut(duration: 0.14), value: hovered)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .contentShape(shape)
            .onHover { hovered = $0 }
    }
}

/// A clock face with a highlighted 5, 10 or 15 minute sector.
private struct SnoozeDial: View {
    let minutes: Int

    var body: some View {
        let angle = Angle.degrees(Double(minutes) * 6)
        ZStack {
            Circle().strokeBorder(lineWidth: 1.4)
            Circle().trim(from: 0, to: CGFloat(minutes) / 60)
                .stroke(lineWidth: 6)
                .frame(width: 7, height: 7)
                .rotationEffect(.degrees(-90))
                .opacity(0.55)
            ForEach([Angle.zero, angle], id: \.degrees) { rotation in
                Capsule().frame(width: 1.4, height: 7)
                    .offset(y: -2.9)
                    .rotationEffect(rotation)
            }
        }
        .frame(width: 18, height: 18)
        .accessibilityHidden(true)
    }
}

private struct GlassSurface: View {
    @Environment(\.accessibilityReduceTransparency) private var opaque
    private let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)

    var body: some View {
        ZStack {
            if opaque {
                shape.fill(Color(hex: 0x284339))
            } else {
                shape.fill(.ultraThinMaterial).environment(\.colorScheme, .dark)
                shape.fill(LinearGradient(colors: [Color(hex: 0xE9FFF3).opacity(0.24),
                                                   Color(hex: 0x214D38).opacity(0.49)],
                                          startPoint: .topLeading, endPoint: .bottomTrailing))
            }
            shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.62), .white.opacity(0.15)],
                                              startPoint: .top, endPoint: .bottom))
        }
        .shadow(color: Color.black.opacity(0.16), radius: 9, y: 5)
    }
}

private struct GlassButton: ButtonStyle {
    enum Kind { case primary, secondary, duration }
    let kind: Kind
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var hovered = false

    init(_ kind: Kind) { self.kind = kind }

    func makeBody(configuration: Configuration) -> some View {
        let bright = kind == .primary || (kind == .duration && hovered)
        let fill = LinearGradient(colors: [Color(hex: 0xFFFEF4), Color(hex: 0xF8EBBB)],
                                  startPoint: .topLeading, endPoint: .bottomTrailing)
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(bright ? Color(hex: 0x162E24) : .white)
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .background {
                Capsule().fill(.white.opacity(kind == .duration ? 0.13 : (hovered ? 0.14 : 0)))
                Capsule().fill(fill).opacity(bright ? 1 : 0)
            }
            .overlay(Capsule().strokeBorder(.white.opacity(contrast == .increased ? 0.85 : (kind == .secondary ? 0 : 0.25))))
            .shadow(color: .black.opacity(bright ? 0.12 : 0), radius: 3, y: 1)
            .contentShape(Capsule())
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.78 : 1)
            .animation(.easeOut(duration: 0.16), value: hovered)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
            .onHover { hovered = $0 }
    }
}
