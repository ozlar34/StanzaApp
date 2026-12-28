import SwiftUI

/// The thing with its check circle. A check shows briefly before the thing is replaced.
struct ThingLabel: View {
    let text: String
    let done: Bool
    var size: CGFloat = 14
    let onCheck: () -> Void
    let onUncheck: () -> Void
    var onEdit: (() -> Void)?
    @State private var checking = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var checked: Bool { done || checking }

    var body: some View {
        HStack(spacing: 7) {
            Button(action: toggle) {
                ZStack {
                    Circle().fill(checked ? Color(hex: 0xF8EBBB) : Color(hex: 0x0C2624).opacity(0.4))
                    Circle().strokeBorder(Color(hex: 0xF8EBBB), lineWidth: 1.6)
                    if checked {
                        Image(systemName: "checkmark").font(.system(size: 9.5, weight: .heavy))
                            .foregroundStyle(Color(hex: 0x162E24))
                    }
                }
                .frame(width: 19, height: 19)
                .padding(4).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(-4)
            .accessibilityLabel(checked ? "Mark as not done" : "Mark as done")
            .accessibilityValue(text)
            .help(checked ? "Not done yet" : "Done")
            Group {
                if let onEdit, !checked {
                    Button(action: onEdit) { title }
                        .buttonStyle(.plain).help(text + "\nClick to change")
                } else {
                    title.help(text)
                }
            }
        }
        .animation(.easeOut(duration: reduceMotion ? 0 : 0.15), value: checked)
        // The same view can go on to show another thing.
        .onChange(of: text) { _ in checking = false }
        .onChange(of: done) { _ in checking = false }
    }

    private var title: some View {
        Text(text)
            .font(.system(size: size, weight: size > 15 ? .semibold : .medium, design: .rounded))
            .strikethrough(checked).opacity(checked ? 0.8 : 1)
            .lineLimit(1).truncationMode(.tail)
            .contentShape(Rectangle())
    }

    private func toggle() {
        if done { return onUncheck() }
        guard !checking else { return }
        checking = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            // A second look: the circle can be gone, but the check still counts.
            onCheck()
        }
    }
}

/// The text field on the meadow, shared by asking and changing.
struct ThingField: View {
    let placeholder: String
    @Binding var text: String
    let onSubmit: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        TextField("", text: $text, prompt: Text(placeholder).foregroundColor(.white.opacity(0.72)))
            .textFieldStyle(.plain)
            .font(.system(size: 15))
            .foregroundStyle(.white)
            .focused($focused)
            .onSubmit(onSubmit)
            .padding(.horizontal, 13)
            .frame(height: 38)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0x0C2624).opacity(0.65)))
            .overlay(RoundedRectangle(cornerRadius: 12)
                .strokeBorder(.white.opacity(focused ? 0.65 : 0.35)).allowsHitTesting(false))
            .environment(\.colorScheme, .dark)
            .accessibilityLabel(placeholder)
            .onAppear { DispatchQueue.main.async { focused = true } }
    }
}
