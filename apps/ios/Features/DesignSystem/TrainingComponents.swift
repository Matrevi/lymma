import SwiftUI

enum Palette {
    static let muted = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(white: 0.78, alpha: 1) : UIColor(white: 0.36, alpha: 1)
    })
    static let success = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(red: 0.38, green: 0.86, blue: 0.64, alpha: 1)
            : UIColor(red: 0.03, green: 0.47, blue: 0.33, alpha: 1)
    })
    static let sun = Color("Sun")
    static let honey = Color("Honey")
    static let ink = Color("Ink")
    static let amber = Color("Amber")
    static let homeCanvas = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? .black : UIColor(red: 247/255, green: 247/255, blue: 244/255, alpha: 1)
    })
    static let group = Color(uiColor: .secondarySystemGroupedBackground)
    static let canvas = Color(uiColor: .systemGroupedBackground)
}

struct PrimaryAction: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    var fillsWidth = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(enabled ? Palette.ink : .secondary)
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: fillsWidth ? .infinity : nil, minHeight: 52)
            .actionSurface(tint: configuration.isPressed ? Palette.honey : Palette.sun, interactive: true)
            .contentShape(Capsule())
    }
}

struct TrainingMetric: View {
    let title: String
    let value: String
    let unit: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(value).font(.system(.largeTitle, design: .rounded, weight: .bold)).monospacedDigit()
                Text(unit).font(.subheadline.weight(.medium))
            }
            .fixedSize(horizontal: true, vertical: false)
            Text(title).foregroundStyle(Palette.muted).font(.subheadline)
        }
        .accessibilityElement(children: .combine)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct FailureNotice: View {
    let message: String

    var body: some View {
        Label {
            Text(message).font(.callout)
        } icon: {
            Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
        }
        .accessibilityElement(children: .combine)
    }
}

struct RepInput: View {
    @Binding var input: String
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 12) {
            adjustment(-1)
            TextField("次数", text: $input)
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
                .monospacedDigit()
                .multilineTextAlignment(.center)
                .keyboardType(.numberPad)
                .focused($focused)
                .accessibilityLabel("实际完成次数")
                .accessibilityIdentifier("reps")
            adjustment(1)
        }
    }

    private func adjustment(_ delta: Int) -> some View {
        let current = Int(input) ?? 0
        return Button {
            focused = false
            input = String(current + delta)
        } label: {
            Image(systemName: delta > 0 ? "plus" : "minus")
                .font(.title3.bold())
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .frame(width: 48, height: 48)
                .actionSurface(in: Circle(), interactive: true)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(delta > 0 ? "增加一次" : "减少一次")
        .accessibilityIdentifier(delta > 0 ? "increment" : "decrement")
        .disabled(delta < 0 ? current <= 0 : current == Int.max)
    }
}
