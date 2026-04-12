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
        VStack(spacing: 0) {
            // State indicator with color dot
            HStack(spacing: 6) {
                Circle()
                    .fill(stateColor)
                    .frame(width: 6, height: 6)
                Text(stateTitle.uppercased())
                    .font(.system(size: 11, weight: .medium, design: .default))
                    .tracking(2)
                    .foregroundColor(stateColor)
            }
            .padding(.top, 20)
            .padding(.bottom, 8)
            .animation(.easeInOut(duration: 0.4), value: engine.state)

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
                        stateColor,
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
                    Text(engine.formattedTime)
                        .font(.system(size: 36, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(.primary)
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
                    Image(systemName: "forward.end")
                        .font(.system(size: 14, weight: .medium))
                        .frame(width: 40, height: 32)
                        .contentShape(Rectangle())
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(Color.primary.opacity(0.06))
                        )
                }
                .buttonStyle(.plain)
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
            }
            .foregroundColor(.secondary)
            .padding(.top, 10)
            .padding(.bottom, 4)

            // Quit
            Button(action: { NSApplication.shared.terminate(nil) }) {
                Text("Quit")
                    .font(.system(size: 12, weight: .regular))
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                    .padding(.vertical, 8)
            }
            .buttonStyle(.plain)
            .padding(.bottom, 12)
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
    }

    // MARK: - Inline edit helpers

    private func beginEdit() {
        editBuffer = engine.formattedTime
        isEditingTime = true
        // Defer focus to next runloop tick so the TextField exists.
        DispatchQueue.main.async { timeFieldFocused = true }
    }

    private func cancelEdit() {
        isEditingTime = false
        timeFieldFocused = false
    }

    private func commitEdit() {
        defer { cancelEdit() }
        let parts = editBuffer.split(separator: ":")
        guard parts.count == 2,
              let mm = Int(parts[0]), let ss = Int(parts[1]),
              mm >= 0, mm <= 99, ss >= 0, ss <= 59 else { return }
        let total = mm * 60 + ss
        guard total >= 1 else { return }
        engine.setCurrentCycleSeconds(total)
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

    private var stateTitle: String {
        switch engine.state {
        case .sitting: return "Sitting"
        case .standing: return "Standing"
        case .paused: return "Paused"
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
