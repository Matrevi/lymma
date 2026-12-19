import SwiftUI

struct AppearanceSelector: View {
    @Binding var selection: PhoneAppearance
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        if size >= .xxLarge {
            ForEach(PhoneAppearance.allCases, id: \.self) { option in
                choice(option, compact: true)
            }
        } else {
            HStack(alignment: .top, spacing: 12) {
                ForEach(PhoneAppearance.allCases, id: \.self) { option in
                    choice(option, compact: false)
                }
            }
            .padding(.vertical, 12)
        }
    }

    private func choice(_ option: PhoneAppearance, compact: Bool) -> some View {
        let selected = selection == option
        let layout = compact ? AnyLayout(HStackLayout()) : AnyLayout(VStackLayout(spacing: 12))
        return Button {
            selection = option
        } label: {
            layout {
                if !compact {
                    AppearanceSample(appearance: option, selected: selected)
                }
                Text(option.label).font(compact ? .body : .subheadline.weight(.medium))
                if compact { Spacer() }
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .symbolRenderingMode(.palette).foregroundStyle(Palette.ink, Palette.sun)
                        .font(.title2)
                } else {
                    Image(systemName: "circle").foregroundStyle(.secondary).font(.title2)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(option.label)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("appearance." + option.rawValue)
    }
}

/// 始终按各自的外观画预览，避免套用正在切换的环境配色。
private struct AppearanceSample: View {
    let appearance: PhoneAppearance
    let selected: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let edge = RoundedRectangle(cornerRadius: 15, style: .continuous)
        let highlight = scheme == .dark ? Palette.sun : Palette.amber
        Color.clear
            .aspectRatio(0.60, contentMode: .fit)
            .overlay {
                switch appearance {
                case .light: sample(dark: false)
                case .dark: sample(dark: true)
                case .system:
                    sample(dark: false)
                    sample(dark: true).mask {
                        HStack(spacing: 0) { Color.clear; Color.black }
                    }
                }
            }
            .clipShape(edge)
            .overlay { edge.strokeBorder(selected ? highlight : .secondary.opacity(0.35), lineWidth: selected ? 2 : 1) }
            .accessibilityHidden(true)
    }

    private func sample(dark: Bool) -> some View {
        GeometryReader { proxy in
            let unit = proxy.size.width
            let tile = RoundedRectangle(cornerRadius: unit * 0.07)
            VStack(spacing: unit * 0.09) {
                Spacer(minLength: 0)
                HStack(spacing: unit * 0.06) {
                    Circle().trim(from: 0, to: 0.74)
                        .stroke(Palette.sun, style: StrokeStyle(lineWidth: unit * 0.04, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .frame(width: unit * 0.21, height: unit * 0.21)
                    VStack(spacing: unit * 0.05) {
                        Capsule().fill(.white.opacity(0.65)).frame(height: unit * 0.04)
                        Capsule().fill(.white.opacity(0.38)).frame(height: unit * 0.04)
                    }
                }
                .padding(unit * 0.08)
                .background(Color(white: 0.13), in: tile)
                HStack(spacing: unit * 0.06) {
                    tile
                    tile
                }
                .foregroundStyle(Color(white: dark ? 0.30 : 0.87))
                .frame(height: unit * 0.32)
                Spacer(minLength: 0)
                Capsule().fill(dark ? Color.white : .black).frame(width: unit * 0.29, height: 3)
            }
            .padding(unit * 0.1)
            .background(Color(white: dark ? 0.07 : 0.96))
        }
    }
}
