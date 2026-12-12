import SwiftUI
import AppKit

struct MenuView: View {
    @ObservedObject var engine: TimerEngine

    @State private var isEditingTime: Bool = false
    @State private var editBuffer: String = ""
    @State private var pulseOpacity: Double = 1.0
    @FocusState private var timeFieldFocused: Bool

    private static let sittingColor = Color(red: 0.40, green: 0.55, blue: 1.0)
    private static let standingColor = Color(red: 1.0, green: 0.60, blue: 0.20)

    var body: some View {
        ZStack {
            if isEditingTime {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { cancelEdit() }
            }
        VStack(spacing: 0) {
            // Top row: state indicator (centered) + quit button (top-right)
            ZStack {
                HStack(spacing: 6) {
                    Circle()
                        .fill(stateColor)
                        .frame(width: 6, height: 6)
                    Text(stateTitle.uppercased())
                        .font(.system(size: 11, weight: .medium, design: .default))
                        .tracking(2)
                        .foregroundColor(stateColor)
                }
                .animation(.easeInOut(duration: 0.4), value: engine.state)

                HStack {
                    Spacer()
                    Button(action: { NSApplication.shared.terminate(nil) }) {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(.secondary)
                            .frame(width: 20, height: 20)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Quit")
                }
            }
            .padding(.top, 14)
            .padding(.horizontal, 10)
            .padding(.bottom, 8)

            // Circular progress ring + countdown
            ZStack {
                // Track
                Circle()
                    .stroke(stateColor.opacity(0.08), lineWidth: 4)
                    .frame(width: 120, height: 120)

                // Progress
                Circle()
                    .trim(from: 0, to: progressFraction)
                    .stroke(
                        // Overtime: the ring is full; dim it so it reads as
                        // "waiting for you", not as a loud solid circle.
                        stateColor.opacity(engine.isOvertime ? 0.35 : 1.0),
                        style: StrokeStyle(
                            lineWidth: 4,
                            lineCap: .round,
                            dash: engine.state == .paused ? [2, 6] : []
                        )
                    )
                    .frame(width: 120, height: 120)
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 1), value: progressFraction)

                // Faint radial glow behind the time text
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [stateColor.opacity(0.15), .clear],
                            center: .center,
                            startRadius: 0,
                            endRadius: 50
                        )
                    )
                    .frame(width: 100, height: 100)

                // Time (editable)
                if isEditingTime {
                    TextField("", text: $editBuffer)
                        .textFieldStyle(.plain)
                        .multilineTextAlignment(.center)
                        .font(.system(size: 36, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(.primary)
                        .frame(width: 110)
                        .focused($timeFieldFocused)
                        .onSubmit { commitEdit() }
                        .onExitCommand { cancelEdit() }
                        .onChange(of: timeFieldFocused, perform: { focused in
                            if !focused && isEditingTime { cancelEdit() }
                        })
                } else {
                    // Overtime drops the "+" (it pushed the digits past the
                    // ring) and says what to do in a caption instead.
                    VStack(spacing: 2) {
                        Text(ringTime)
                            .font(.system(size: 36, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(.primary)
                            // Shrink rather than cross the ring on long overtime.
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                            .frame(maxWidth: 100)
                        if engine.isOvertime {
                            Text("TIME TO \(switchTargetLabel == "standing" ? "STAND" : "SIT")")
                                .font(.system(size: 8, weight: .semibold))
                                .tracking(1.5)
                                .foregroundColor(stateColor)
                        }
                    }
                    .opacity(engine.state == .paused ? pulseOpacity : 1.0)
                    .contentShape(Rectangle())
                    .onTapGesture { beginEdit() }
                }
            }
            .padding(.vertical, 16)
            .animation(.easeInOut(duration: 0.4), value: engine.state)

            // Controls
            HStack(spacing: 12) {
                Button(action: { engine.resetCurrent() }) {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 14, weight: .medium))
                        .frame(width: 40, height: 32)
                        .contentShape(Rectangle())
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(Color.primary.opacity(0.06))
                        )
                }
                .buttonStyle(.plain)

                Button(action: { engine.toggleRunning() }) {
                    Image(systemName: engine.isRunning ? "pause" : "play")
                        .font(.system(size: 14, weight: .medium))
                        .frame(width: 40, height: 32)
                        .contentShape(Rectangle())
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(Color.primary.opacity(0.06))
                        )
                }
                .buttonStyle(.plain)

                Button(action: { engine.switchNow() }) {
                    Image(systemName: switchTargetIcon)
                        .font(.system(size: 14, weight: .medium))
                        .frame(width: 40, height: 32)
                        .contentShape(Rectangle())
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(Color.primary.opacity(0.06))
                        )
                }
                .buttonStyle(.plain)
                .help("Switch to \(switchTargetLabel)")
            }
            .padding(.bottom, 20)

            // Divider
            Rectangle()
                .fill(Color.primary.opacity(0.06))
                .frame(height: 1)
                .padding(.horizontal, 20)

            // Today's totals with SF Symbol icons
            HStack(spacing: 6) {
                Image(systemName: "figure.stand")
                    .font(.system(size: 10))
                Text(formatMinutes(engine.todayStandingSeconds))
                    .font(.system(size: 10, weight: .regular))
                    .monospacedDigit()
                Text("·")
                    .font(.system(size: 10))
                    .padding(.horizontal, 2)
                Image(systemName: "figure.seated.side")
                    .font(.system(size: 10))
                Text(formatMinutes(engine.todaySittingSeconds))
                    .font(.system(size: 10, weight: .regular))
                    .monospacedDigit()

                Button(action: { engine.resetTodayTotals() }) {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundColor(.secondary)
                        .frame(width: 16, height: 16)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Reset today's totals")
                .padding(.leading, 4)
            }
            .foregroundColor(.secondary)
            .padding(.top, 10)
            .padding(.bottom, 14)
        }
        .frame(width: 200)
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

    private func formatMinutes(_ seconds: Int) -> String {
        let minutes = seconds / 60
        if minutes < 60 {
            return "\(minutes)m"
        }
        let h = minutes / 60
        let m = minutes % 60
        return m == 0 ? "\(h)h" : "\(h)h\(m)m"
    }

    // MARK: - Helpers

    /// Time inside the ring: no overtime "+" (the caption says it), and
    /// H:MM:SS from one hour on, so "163:33" reads as "2:43:33".
    private var ringTime: String {
        let total = abs(engine.currentSeconds)
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s)
                     : String(format: "%02d:%02d", m, s)
    }

    private var stateTitle: String {
        switch engine.state {
        case .sitting: return "Sitting"
        case .standing: return "Standing"
        case .paused: return "Paused"
        }
    }

    // Show the icon of the mode you're switching *to* — so the button
    // communicates destination, not action.
    private var switchTargetIcon: String {
        switch engine.activeMode {
        case .sitting: return "figure.stand"
        case .standing: return "figure.seated.side"
        case .paused: return "figure.stand"
        }
    }

    private var switchTargetLabel: String {
        switch engine.activeMode {
        case .sitting: return "standing"
        case .standing: return "sitting"
        case .paused: return "standing"
        }
    }

    private var stateColor: Color {
        switch engine.state {
        case .sitting: return Self.sittingColor
        case .standing: return Self.standingColor
        case .paused: return .secondary
        }
    }

    private var totalDuration: Double {
        // Use activeMode so the ring keeps the correct denominator while
        // paused — otherwise paused-in-standing would use sitting's duration
        // and the ring would under-report progress.
        switch engine.activeMode {
        case .sitting: return Double(TimerEngine.sittingDuration)
        case .standing: return Double(TimerEngine.standingDuration)
        case .paused: return Double(TimerEngine.sittingDuration)  // unreachable
        }
    }

    private var progressFraction: Double {
        let elapsed = totalDuration - Double(engine.currentSeconds)
        return max(0, min(1, elapsed / totalDuration))
    }
}
