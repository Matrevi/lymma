import SwiftUI

/// 数字只在读数变化时滚动，缺测值仍由原标签显示。
private struct RollingNumber: ViewModifier {
    let value: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if let value, !reduceMotion {
            content
                .contentTransition(.numericText(value: Double(value)))
                .animation(.smooth(duration: 0.28), value: value)
        } else {
            content
        }
    }
}

extension View {
    func rollingNumber(_ value: Int?) -> some View {
        modifier(RollingNumber(value: value))
    }
}

/// 只给图形做一次反馈，外层按钮的热区和读屏状态不参与动画。
struct SelectionMark: View {
    enum Kind { case heart, bookmark, bag }

    let kind: Kind
    let selected: Bool
    let trigger: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var icon: some View {
        let name: String = switch kind {
        case .heart: selected ? "heart.fill" : "heart"
        case .bookmark: selected ? "bookmark.fill" : "bookmark"
        case .bag: "bag"
        }
        return Image(systemName: name)
            .foregroundStyle(selected && kind != .bag ? Palette.amber : Color.primary)
    }

    var body: some View {
        if reduceMotion {
            icon
        } else {
            let shape = kind
            let active = selected
            icon.keyframeAnimator(initialValue: CGFloat(1), trigger: trigger) { image, phase in
                let pulse = active ? sin(.pi * phase) * (1 - phase) : 0
                image
                    .scaleEffect(1 - 0.36 * pulse * cos(2 * .pi * phase))
                    .offset(y: shape == .bookmark ? -9 * pulse : 0)
                    .background {
                        if active, shape == .heart, phase < 1 {
                            HeartHalo(phase: phase)
                        }
                    }
            } keyframes: { _ in
                MoveKeyframe(0)
                LinearKeyframe(1, duration: 0.48)
            }
        }
    }
}

private struct HeartHalo: View {
    let phase: CGFloat

    var body: some View {
        let travel = 1 - pow(1 - phase, 3)
        ZStack {
            Circle().stroke(Palette.honey, lineWidth: 1.3)
                .scaleEffect(0.35 + travel * 0.65)
                .opacity(max(0, 1 - 1.6 * phase))
            ForEach(0..<8) { index in
                let long = index.isMultiple(of: 2)
                Circle().fill(long ? Palette.amber : Palette.sun)
                    .frame(width: long ? 3.5 : 2.5)
                    .scaleEffect(1 - phase * phase)
                    .offset(y: -7 - (long ? 14 : 10) * travel)
                    .rotationEffect(.degrees(Double(index) * 45 + 22.5))
            }
        }
        .frame(width: 36, height: 36)
        .opacity(1 - phase * phase)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
