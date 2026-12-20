import SwiftUI

/// 杯内蓝色表示剩余量。相同组件用于饮食、计划预览与首页。
struct WaterGlass: View {
    let amount: Int
    let plan: HydrationPlan
    var tilt: Double = 0
    var showsLevel = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let level = plan.remainingFraction(after: amount)
        let angle = tilt
        ZStack {
            Tumbler().fill(.linearGradient(colors: [.secondary.opacity(0.16), .clear, .secondary.opacity(0.13)],
                                           startPoint: .leading, endPoint: .trailing))
            Group {
                if !showsLevel {
                    Color.clear
                } else if reduceMotion {
                    Self.liquid(level, wave: 0, angle: 0)
                } else {
                    Color.clear.keyframeAnimator(initialValue: 1.0, trigger: amount) { surface, phase in
                        surface.overlay {
                            Self.liquid(level, wave: sin(phase * .pi * 4) * (1 - phase), angle: angle)
                                .animation(.smooth(duration: 0.44), value: level)
                        }
                    } keyframes: { _ in
                        MoveKeyframe(0)
                        LinearKeyframe(1, duration: 0.74)
                    }
                }
            }
            .clipShape(Tumbler())
            Capsule().fill(.white.opacity(0.52)).frame(width: 2)
                .padding(.vertical, 7).rotationEffect(.degrees(-6)).offset(x: -8)
            let rim = Color.primary.opacity(contrast == .increased ? 0.85 : (scheme == .dark ? 0.62 : 0.38))
            Tumbler().stroke(rim, lineWidth: 1.1)
            Ellipse().stroke(rim, lineWidth: 1).frame(height: 5).frame(maxHeight: .infinity, alignment: .top)
        }
        .frame(width: 30, height: 36)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    nonisolated private static func liquid(_ level: Double, wave: Double, angle: Double) -> some View {
        ZStack {
            WaterLevel(level: level, wave: -wave, angle: angle).fill(.cyan.opacity(0.6))
            WaterLevel(level: level, wave: wave, angle: angle)
                .fill(.linearGradient(colors: [.cyan, .blue], startPoint: .top, endPoint: .bottom))
        }
        .padding(.top, 5)
    }
}

private struct Tumbler: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        var path = Path()
        path.move(to: CGPoint(x: 0, y: 2.5))
        path.addQuadCurve(to: CGPoint(x: w, y: 2.5), control: CGPoint(x: w / 2, y: -2.5))
        path.addLine(to: CGPoint(x: w - 3.5, y: h - 3))
        path.addCurve(to: CGPoint(x: 3.5, y: h - 3), control1: CGPoint(x: w - 4, y: h + 1),
                      control2: CGPoint(x: 4, y: h + 1))
        path.closeSubpath()
        return path
    }
}

struct WaterLevel: Shape {
    var level: Double
    let wave: Double
    let angle: Double

    nonisolated var animatableData: Double {
        get { level }
        set { level = newValue }
    }

    func path(in rect: CGRect) -> Path {
        guard level > 0 else { return Path() }
        if level >= 1 { return Path(rect) }
        let y = CupLevel.offset(size: rect.size, angle: angle, fraction: level)
        let half = (rect.width * abs(cos(angle)) + rect.height * abs(sin(angle))) / 2
        let bottom = (rect.width * abs(sin(angle)) + rect.height * abs(cos(angle))) / 2
        let crest = wave * 10
        var water = Path()
        water.move(to: CGPoint(x: -half, y: y))
        water.addCurve(to: CGPoint(x: half, y: y),
                       control1: CGPoint(x: -half / 3, y: y - crest),
                       control2: CGPoint(x: half / 3, y: y + crest))
        water.addLine(to: CGPoint(x: half, y: bottom))
        water.addLine(to: CGPoint(x: -half, y: bottom))
        water.closeSubpath()
        let transform = CGAffineTransform(translationX: rect.midX, y: rect.midY).rotated(by: angle)
        // 仅裁切视图仍会让辅助功能边框伸出杯底。直接裁切旋转后的路径。
        let rotated = water.applying(transform)
        return angle == 0 ? rotated : rotated.intersection(Path(rect))
    }
}

struct HydrationLine: View {
    let log: HydrationLog
    let plan: HydrationPlan
    let stacked: Bool
    let onHome: Bool
    var showPlan = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.everyMinute) { context in
            let reading = log.reading(on: context.date, endingAt: context.date)
            let amount = reading ?? 0
            let prompt = showPlan && reading != nil
                ? plan.prompt(for: log, at: context.date, displayed: amount) : ""
            let done = showPlan && amount >= plan.goal
            let layout = stacked || amount >= 10_000 || plan.goal >= 10_000
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 6))
            layout {
                HStack(spacing: 8) {
                    if reading != nil {
                        HomeWaterGlass(onHome: onHome, amount: amount, plan: plan)
                    } else {
                        WaterGlass(amount: amount, plan: plan, showsLevel: false)
                    }
                    let count = Text(verbatim: reading.map(String.init) ?? "—")
                        .font(.system(.title3, design: .rounded, weight: .bold))
                    let target = Text(verbatim: showPlan ? "/\(plan.goal) mL" : " mL")
                        .font(.subheadline.weight(.medium)).foregroundStyle(Palette.muted)
                    let label = Text("已喝 ").font(.subheadline).foregroundStyle(Palette.muted)
                    ViewThatFits(in: .horizontal) {
                        Text("\(label)\(count)\(target)").fixedSize()
                        VStack(alignment: .leading) {
                            Text("\(label)\(count)")
                            target
                        }
                        .lineLimit(1).minimumScaleFactor(0.6)
                    }.monospacedDigit().rollingNumber(amount)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 4) {
                    if done { Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.success) }
                    Text(prompt).monospacedDigit()
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(prompt == "该喝水了" ? Color.primary : Palette.muted)
                .fixedSize(horizontal: !stacked, vertical: true)
                .contentTransition(reduceMotion ? .identity : .opacity)
                .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: prompt)
            }
            .padding(.vertical, stacked ? 12 : 5)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: reading == nil ? "饮水未记录" : "已喝\(amount)毫升"
                + (showPlan ? "，目标\(plan.goal)毫升，还剩\(max(0, plan.goal - amount))毫升，\(prompt)" : "")))
            .accessibilityIdentifier("homeWater")
        }
    }
}
