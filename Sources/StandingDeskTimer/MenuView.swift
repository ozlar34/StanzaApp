import SwiftUI
import AppKit

/// The menu bar panel. Top to bottom: state, timer, one caption, two buttons,
/// then today's clean sits. Three words (sit, move, clean), two colours
/// (indigo = sit and clean, amber = move).
struct MenuView: View {
    @ObservedObject var engine: TimerEngine

    @State private var isEditingTime: Bool = false
    @State private var editBuffer: String = ""
    @State private var pulseOpacity: Double = 1.0
    @FocusState private var timeFieldFocused: Bool

    static let sitColor = Color(red: 0.40, green: 0.55, blue: 1.0)
    static let moveColor = Color(red: 1.0, green: 0.60, blue: 0.20)
    /// Amber and indigo, lightened for text on the dark panel.
    static let moveInk = Color(red: 1.0, green: 0.68, blue: 0.36)
    static let sitInk = Color(red: 0.56, green: 0.66, blue: 1.0)
    private static let moveButtonInk = Color(red: 0.12, green: 0.06, blue: 0.01)
    /// The break card's night ink and warm paper text, so panel and card are one family.
    static let ink = Color(red: 0.065, green: 0.074, blue: 0.135)
    static let paper = Color(red: 1, green: 0.97, blue: 0.91)

    var body: some View {
        ZStack {
            if isEditingTime {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { cancelEdit() }
            }
        VStack(spacing: 0) {
            header
            timer
                .padding(.top, 16)
            caption
                .padding(.top, 4)
            controls
                .padding(.top, 24)
            Rectangle()
                .fill(Color.primary.opacity(0.08))
                .frame(height: 1)
                .padding(.vertical, 16)
            StanzaStrip(sits: engine.todaySits)
        }
        .padding(16)
        .frame(width: 240)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(
            RadialGradient(colors: [glowColor.opacity(glowStrength), .clear],
                           center: .topTrailing, startRadius: 0, endRadius: 220)
                .animation(.easeInOut(duration: 0.6), value: glowStrength)
        )
        .background(Self.ink)
        .environment(\.colorScheme, .dark)
        .onAppear {
            if engine.state == .paused {
                withAnimation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true)) {
                    pulseOpacity = 0.6
                }
            }
        }
        .onChange(of: engine.state, perform: { newState in
            if newState == .paused {
                withAnimation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true)) {
                    pulseOpacity = 0.6
                }
            } else {
                withAnimation(.easeInOut(duration: 0.3)) {
                    pulseOpacity = 1.0
                }
            }
        })
        .onChange(of: engine.isEditingCustomTime, perform: { newValue in
            if newValue == false && isEditingTime { cancelEdit() }
        })
        } // end ZStack
    }

    // MARK: - Parts

    /// State on the left, the ⋯ menu (restart, reset today, quit) on the right.
    private var header: some View {
        HStack {
            headline
                .font(.custom("Georgia", size: 18))
                .foregroundColor(Self.paper)
                .animation(.easeInOut(duration: 0.4), value: stateTitle)
            Spacer()
            Menu {
                Button("Restart this timer") { engine.resetCurrent() }
                Button("Reset today…") { confirmResetToday() }
                Divider()
                Button("Quit Stanza") { NSApplication.shared.terminate(nil) }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.secondary)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Restart, reset today, quit")
        }
        .frame(height: 24)
    }

    @ViewBuilder private var timer: some View {
        if isEditingTime {
            TextField("", text: $editBuffer)
                .textFieldStyle(.plain)
                .multilineTextAlignment(.center)
                .font(.system(size: 36, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundColor(.primary)
                .frame(width: 130)
                .focused($timeFieldFocused)
                .onSubmit { commitEdit() }
                .onExitCommand { cancelEdit() }
                .onChange(of: timeFieldFocused, perform: { focused in
                    if !focused && isEditingTime { cancelEdit() }
                })
        } else {
            Text(timeText)
                .font(.system(size: 36, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundColor(timeInk)
                .shadow(color: sittingOvertime ? Self.moveColor.opacity(0.35) : .clear, radius: 12)
                .lineLimit(1)
                .opacity(engine.state == .paused ? pulseOpacity : 1.0)
                .contentShape(Rectangle())
                .onTapGesture { beginEdit() }
                .help("Click to type a new time")
        }
    }

    @ViewBuilder private var caption: some View {
        Group {
            if engine.state == .standing && engine.breakCredited {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(Self.sitInk)
                    Text("Break counted")
                }
            } else {
                Text(captionText)
            }
        }
        .font(.system(size: 12))
        .foregroundColor(.secondary)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Paused: one Resume button. Otherwise Pause plus the main button, which
    /// names where it takes you.
    @ViewBuilder private var controls: some View {
        if engine.state == .paused {
            mainButton(icon: "play.fill", title: "Resume", color: Self.sitColor, ink: Self.sitInk, loud: false) {
                engine.toggleRunning()
            }
        } else {
            HStack(spacing: 8) {
                Button(action: { engine.toggleRunning() }) {
                    Image(systemName: "pause.fill")
                        .font(.system(size: 12, weight: .medium))
                        .frame(width: 40, height: 36)
                        .contentShape(Rectangle())
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.primary.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .help("Pause")

                if engine.activeMode == .standing {
                    mainButton(icon: nil, title: "Back to desk", color: Self.sitColor, ink: Self.sitInk,
                               loud: engine.breakCredited) {
                        engine.switchNow()
                    }
                } else {
                    mainButton(icon: nil, title: "Move now", color: Self.moveColor, ink: Self.moveInk,
                               loud: engine.isOvertime) {
                        engine.switchNow()
                    }
                }
            }
        }
    }

    /// Quiet (tinted) by default; solid only when it is the thing to do now:
    /// Move now in overtime, Back to desk once the break counted.
    private func mainButton(icon: String?, title: String, color: Color, ink: Color,
                            loud: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let icon {
                    Image(systemName: icon).font(.system(size: 11, weight: .semibold))
                }
                Text(title).font(.system(size: 13, weight: .semibold))
            }
            .foregroundColor(loud ? (color == Self.moveColor ? Self.moveButtonInk : .white) : ink)
            .frame(maxWidth: .infinity, minHeight: 36)
            .contentShape(Rectangle())
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(loud ? color : color.opacity(0.16)))
            .animation(.easeInOut(duration: 0.3), value: loud)
        }
        .buttonStyle(.plain)
    }

    /// Reset wipes today's sits, so it asks first.
    private func confirmResetToday() {
        let alert = NSAlert()
        alert.messageText = "Reset today?"
        alert.informativeText = "This clears today's sits and clean score. It cannot be undone."
        alert.addButton(withTitle: "Reset")
        alert.addButton(withTitle: "Cancel")
        // Return and Esc both cancel; only a click on Reset wipes the day.
        alert.buttons[0].hasDestructiveAction = true
        alert.buttons[0].keyEquivalent = ""
        alert.buttons[1].keyEquivalent = "\r"
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            engine.resetTodayTotals()
        }
    }

    // MARK: - Inline edit helpers

    private func beginEdit() {
        // Drop the overtime "+" so the field holds a plain MM:SS to edit.
        editBuffer = engine.formattedTime.replacingOccurrences(of: "+", with: "")
        isEditingTime = true
        engine.isEditingCustomTime = true
        // Defer focus to next runloop tick so the TextField exists.
        DispatchQueue.main.async { timeFieldFocused = true }
    }

    private func cancelEdit() {
        isEditingTime = false
        timeFieldFocused = false
        engine.isEditingCustomTime = false
    }

    private func commitEdit() {
        defer { cancelEdit() }
        guard let total = parseTimeInput(editBuffer), total >= 1 else { return }
        engine.setCurrentCycleSeconds(total)
    }

    // Accepts: "4" → 4:00, "15" → 15:00, "430" → 4:30, "1230" → 12:30, "4:30" → 4:30.
    // Also tolerates "4.30" and stray whitespace.
    private func parseTimeInput(_ raw: String) -> Int? {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return nil }

        let mm: Int
        let ss: Int
        if let sep = trimmed.firstIndex(where: { $0 == ":" || $0 == "." }) {
            let lhs = trimmed[..<sep]
            let rhs = trimmed[trimmed.index(after: sep)...]
            guard let m = Int(lhs), let s = Int(rhs) else { return nil }
            mm = m; ss = s
        } else {
            guard trimmed.allSatisfy(\.isNumber) else { return nil }
            switch trimmed.count {
            case 1, 2:
                // "4" → 4 min; "15" → 15 min
                guard let m = Int(trimmed) else { return nil }
                mm = m; ss = 0
            case 3:
                // "430" → 4:30
                guard let m = Int(trimmed.prefix(1)), let s = Int(trimmed.suffix(2)) else { return nil }
                mm = m; ss = s
            case 4:
                // "1230" → 12:30
                guard let m = Int(trimmed.prefix(2)), let s = Int(trimmed.suffix(2)) else { return nil }
                mm = m; ss = s
            default:
                return nil
            }
        }

        guard mm >= 0, mm <= 99, ss >= 0, ss <= 59 else { return nil }
        return mm * 60 + ss
    }

    // MARK: - Helpers

    /// MM:SS, H:MM:SS from one hour on, "+" in overtime.
    private var timeText: String {
        let total = abs(engine.currentSeconds)
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        let t = h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
        return engine.currentSeconds < 0 ? "+" + t : t
    }

    /// Sitting past the alert: "time to move" is amber everywhere.
    private var sittingOvertime: Bool { engine.state == .sitting && engine.isOvertime }

    /// One short line: what the time means, or what keeps this sit clean.
    private var captionText: String {
        if engine.state == .paused {
            return engine.activeMode == .standing ? "Break paused" : "until you move"
        }
        if engine.state == .standing {
            let left = max(0, TimerEngine.minMoveSeconds - engine.moveAwaySeconds)
            return "Break counts in \(Self.clock(left))"
        }
        let streak = engine.sittingStreakSeconds
        if !engine.isOvertime {
            return "until you move"
        }
        if streak <= TimerEngine.cleanSitLimit {
            let left = (TimerEngine.cleanSitLimit - streak) / 60 + 1
            return "Move within \(left) min to stay clean"
        }
        return "Long sit"
    }

    private static func clock(_ seconds: Int) -> String {
        String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    private var stateTitle: String {
        switch engine.state {
        case .sitting: return engine.isOvertime ? "Time to move" : "Sitting"
        case .standing: return "Moving"
        case .paused: return "Paused"
        }
    }

    /// Same voice as the break card: one italic word carries the colour.
    private var headline: Text {
        switch engine.state {
        case .sitting where engine.isOvertime:
            return Text("Time to ") + Text("move.").italic().foregroundColor(Self.moveInk)
        case .sitting: return Text("Sitting.").italic().foregroundColor(Self.sitInk)
        case .standing:
            return engine.breakCredited
                ? Text("Break ") + Text("counted.").italic().foregroundColor(Self.sitInk)
                : Text("Keep ") + Text("moving.").italic().foregroundColor(Self.moveInk)
        case .paused: return Text("Paused.").italic()
        }
    }

    /// The glow: faint indigo while sitting, amber when it is time to move or
    /// while moving, indigo again once the break counted.
    private var glowColor: Color {
        if engine.state == .standing && engine.breakCredited { return Self.sitColor }
        return sittingOvertime || engine.state == .standing ? Self.moveColor : Self.sitColor
    }
    private var glowStrength: Double {
        if engine.state == .paused { return 0 }
        return sittingOvertime || engine.state == .standing ? 0.30 : 0.14
    }

    private var timeInk: Color {
        if engine.state == .paused { return Self.paper.opacity(0.45) }
        return sittingOvertime ? Self.moveInk : Self.paper
    }
}
