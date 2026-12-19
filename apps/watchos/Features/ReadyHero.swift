import SwiftUI

/// 准备文案：每页两行，轮换展示。
enum ReadyCopy {
    static let rotation: [[String]] = [
        ["准备好了", "就开练吧～"],
        ["深呼吸", "肩膀放松～"],
        ["第一下", "交给我数～"],
    ]
    static let paused = ["先歇一会儿", "准备好再来～"]

    static func lines(index: Int, paused: Bool, animated: Bool) -> [String] {
        if paused { return Self.paused }
        guard animated else { return rotation[0] }
        return rotation[((index % rotation.count) + rotation.count) % rotation.count]
    }
}

/// “准备中”画面：官方小马 + 逐字起伏、带高光流动的文字，定时轮换文案。
struct ReadyHero: View {
    let paused: Bool
    let animated: Bool
    @State private var index = 0

    var body: some View {
        let lines = ReadyCopy.lines(index: index, paused: paused, animated: animated)
        VStack(spacing: 6) {
            pony
            VStack(spacing: 0) {
                ForEach(Array(lines.enumerated()), id: \.offset) { row, line in
                    WaveText(text: line, row: row, animated: animated)
                }
            }
            .id(lines.joined())
            .transition(animated ? AnyTransition(.blurReplace) : AnyTransition.opacity)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(lines.joined(separator: "，").replacingOccurrences(of: "～", with: ""))
        .task(id: "\(paused)\(animated)") {
            guard animated, !paused else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(4.5))
                if Task.isCancelled { break }
                withAnimation(.smooth(duration: 0.5)) { index += 1 }
            }
        }
    }

    /// 小马上下轻浮，两侧星光交替闪烁。
    private var pony: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20.0, paused: !animated)) { ctx in
            let t = animated ? ctx.date.timeIntervalSinceReferenceDate : 0
            ZStack {
                LymmaPonyMark(size: 54, animated: animated)
                    .offset(y: sin(t * 2.2) * 2.5)
                sparkle(size: 11, x: -46, y: -14, t: t, phase: 0)
                sparkle(size: 8, x: 48, y: -22, t: t, phase: 2.1)
                sparkle(size: 7, x: 40, y: 14, t: t, phase: 4.0)
            }
            .frame(height: 54)
        }
    }

    private func sparkle(size: CGFloat, x: CGFloat, y: CGFloat, t: Double, phase: Double) -> some View {
        let w = animated ? (sin(t * 2.6 + phase) + 1) / 2 : 0.6
        return Image(systemName: "sparkle")
            .font(.system(size: size, weight: .bold))
            .foregroundStyle(LymmaColor.sun)
            .opacity(0.25 + 0.75 * w)
            .scaleEffect(0.7 + 0.5 * w)
            .offset(x: x, y: y)
    }
}

/// 一行逐字起伏的文字：每个字错开相位上下浮动，暖黄到奶油色的高光沿字流动；末尾的“～”摆动更大。
struct WaveText: View {
    let text: String
    let row: Int
    let animated: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24.0, paused: !animated)) { ctx in
            let t = animated ? ctx.date.timeIntervalSinceReferenceDate : 0
            HStack(spacing: 1) {
                ForEach(Array(text.enumerated()), id: \.offset) { i, ch in
                    let k = Double(i) + Double(row) * 2.3
                    let isTilde = ch == "～"
                    let glow = (sin(t * 2.0 - k * 0.65) + 1) / 2
                    Text(String(ch))
                        .font(.system(size: 21, weight: .heavy, design: .rounded))
                        .foregroundStyle(LymmaColor.sun.mix(with: LymmaColor.brandCream, by: animated ? glow * 0.85 : 0))
                        .offset(y: animated ? sin(t * 3.2 + k * 0.75) * (isTilde ? 3.5 : 2.2) : 0)
                        .rotationEffect(.degrees(animated && isTilde ? sin(t * 3.2 + k) * 14 : 0))
                }
            }
        }
    }
}
