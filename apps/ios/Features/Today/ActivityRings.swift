import SwiftUI

/// 主环有内侧刻度，小环只保留进度。数值始终由 Gauge 的文字标签提供。
private struct ActivityRingStyle: GaugeStyle {
    let dial: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var scheme

    func makeBody(configuration: Configuration) -> some View {
        let width: CGFloat = dial ? 12 : 8
        let dark = dial || scheme == .dark
        let track = dark ? Color.white.opacity(0.18) : Color.black.opacity(0.08)
        ZStack {
            Circle().strokeBorder(track, lineWidth: width)
            Circle().inset(by: width / 2)
                .trim(from: 0, to: configuration.value)
                .stroke(!dark && contrast == .increased ? Palette.amber : Palette.sun,
                        style: StrokeStyle(lineWidth: width, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(reduceMotion ? nil : .easeOut(duration: 0.24), value: configuration.value)
            if dial {
                Canvas { context, size in
                    let radius = min(size.width, size.height) / 2 - width - 6
                    var marks = Path()
                    for index in 0..<36 {
                        let angle = Double(index) * .pi / 18
                        func point(_ r: CGFloat) -> CGPoint {
                            CGPoint(x: size.width / 2 + r * cos(angle), y: size.height / 2 + r * sin(angle))
                        }
                        marks.move(to: point(radius))
                        marks.addLine(to: point(radius - (index.isMultiple(of: 3) ? 6 : 3)))
                    }
                    context.stroke(marks, with: .color(.white.opacity(0.6)), lineWidth: 1)
                }.accessibilityHidden(true)
            }
            configuration.currentValueLabel
        }.aspectRatio(1, contentMode: .fit)
    }
}

struct EnergyCard: View {
    let progress: EnergyProgress
    let column: CGFloat
    let stacked: Bool
    let configure: () -> Void
    let edit: () -> Void
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.colorScheme) private var scheme
    @ScaledMetric(relativeTo: .largeTitle) private var figure: CGFloat = 44

    var body: some View {
        let current = progress.consumed.map(String.init) ?? "—"
        let goal = String(progress.goal)
        let wide = stacked || current.count + goal.count > 7
        let layout = wide ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 16))
        layout {
            Gauge(value: progress.fraction ?? 0) {
                Text("活动消耗进度")
            } currentValueLabel: {
                Text(progress.percent.map { "\($0)%" } ?? "—")
                    .font(.system(size: wide ? 32 : column / 5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }
            .gaugeStyle(ActivityRingStyle(dial: true))
            .frame(width: wide ? 156 : column, height: wide ? 156 : column)
            .accessibilityValue(progress.percent.map { "百分之\($0)" } ?? "暂无读数")
            .accessibilityIdentifier("energyRing")
            VStack(alignment: wide ? .center : .leading, spacing: 4) {
                Button(action: configure) {
                    Label("今日消耗", systemImage: "slider.horizontal.3")
                        .font(.title2.weight(.semibold))
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
                .accessibilityIdentifier("editGoal")
                .accessibilityHint("在运动计划里设置消耗目标和训练循环")
                Button(action: edit) {
                    let amount = Text(current).font(.system(size: figure, weight: .semibold, design: .rounded))
                    let target = Text("/\(goal)").font(.title2.weight(.semibold))
                    let unit = Text(" 大卡").font(.headline)
                    Text("\(amount)\(target)\(unit)")
                        .monospacedDigit()
                        .lineLimit(size.isAccessibilitySize ? nil : 1)
                        .minimumScaleFactor(size.isAccessibilitySize ? 1 : 0.76)
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
                .accessibilityIdentifier("energyReading")
                .accessibilityLabel("已消耗\(current)大卡，目标\(goal)大卡")
                .accessibilityHint("填写今日活动消耗")
            }
            .buttonStyle(.plain)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: wide ? .center : .leading)
        .padding(.horizontal, 16).padding(.vertical, column > 128 ? 28 : 24)
        .background(scheme == .dark ? Color(white: 0.14) : Palette.ink, in: .rect(cornerRadius: 20))
    }
}

struct WeekCard: View {
    let progress: WeekProgress?
    let goals: TrainingGoals
    let column: CGFloat
    let stacked: Bool

    var body: some View {
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16)) :
            AnyLayout(HStackLayout(spacing: 16))
        let days = progress.map { String($0.days) } ?? "—"
        let focus = progress?.focus.rawValue ?? "—"
        let diameter: CGFloat = stacked ? 116 : column > 128 ? 112 : 104
        layout {
            Gauge(value: min(Double(progress?.days ?? 0) / Double(goals.days), 1)) {
                Text("本周训练天数")
            } currentValueLabel: {
                Text("\(days)/\(goals.days) 天")
                    .font(.system(size: stacked ? 24 : 20, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }
            .gaugeStyle(ActivityRingStyle(dial: false))
            .frame(width: diameter, height: diameter)
            .frame(width: stacked ? nil : column)
            VStack(alignment: .leading, spacing: 8) {
                Text("本周进度").font(.title2.weight(.semibold))
                Text("\(goals.split.rawValue) · \(focus)").font(.body.weight(.medium))
            }
            if !stacked {
                Spacer(minLength: 0)
                CardChevron()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16).padding(.vertical, 20)
        .background(Palette.group, in: .rect(cornerRadius: 20))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("本周进度，已训练\(days)天，目标\(goals.days)天，\(goals.split.rawValue)，\(focus)")
    }
}
