import SwiftUI

struct HealthMetrics: View {
    static let berry = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(red: 1, green: 0.53, blue: 0.71, alpha: 1)
            : UIColor(red: 0.59, green: 0.16, blue: 0.36, alpha: 1)
    })

    let day: HealthDiary.Day
    let today: Bool
    let waterPlan: () -> Void
    @Environment(FrontendSession.self) private var session
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let stacked = size >= .xxLarge
        let layout = stacked ? AnyLayout(VStackLayout(spacing: 16)) : AnyLayout(HStackLayout(spacing: 14))
        VStack(spacing: 14) {
            layout {
                NavigationLink(value: PhoneRoute.training) {
                    reading("运动消耗", symbol: "flame.fill", value: day.energy,
                            goal: session.hasGoals ? session.goals.calories : nil, color: Palette.honey)
                }
                .accessibilityIdentifier("healthTraining")
                .accessibilityHint("打开训练工具和身体指标")
                if !stacked { Divider().frame(height: 76) }
                NavigationLink(value: PhoneRoute.meals) {
                    reading(day.incomplete ? "已统计摄入" : "饮食摄入", symbol: "fork.knife",
                            value: day.intake, goal: session.food.goal, color: Self.berry)
                }
                .accessibilityIdentifier("healthNutrition")
                .accessibilityHint("打开今日饮食、菜谱和排餐")
            }
            Divider()
            Button(action: waterPlan) {
                VStack(spacing: 8) {
                    layout {
                        Label("饮水", systemImage: "drop.fill").labelStyle(MetricLabel(color: .blue))
                        if !stacked { Spacer() }
                        HStack(alignment: .firstTextBaseline, spacing: 0) {
                            Text(day.water.map(String.init) ?? "—").font(.title3.bold()).rollingNumber(day.water)
                            Text(verbatim: today ? "/\(session.waterPlan.goal) mL" : " mL").foregroundStyle(Palette.muted)
                        }.monospacedDigit()
                    }
                    if today { gauge(day.water, goal: session.waterPlan.goal, color: .blue) }
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
            }
            .accessibilityLabel("饮水计划")
            .accessibilityValue((day.water.map(String.init) ?? "未记录") + (day.water == nil ? "" : " 毫升"))
            .accessibilityIdentifier("healthWater")
        }
        .buttonStyle(.plain).healthGroup()
    }

    private func reading(_ title: String, symbol: String, value: Int?, goal: Int?, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                Label(title, systemImage: symbol).labelStyle(MetricLabel(color: color))
                Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.muted).accessibilityHidden(true)
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value.map(String.init) ?? "—")
                    .font(.system(.largeTitle, design: .rounded, weight: .bold))
                    .monospacedDigit().rollingNumber(value)
                Text("大卡").font(.subheadline.weight(.medium))
            }
            .lineLimit(1).minimumScaleFactor(0.65)
            if today { gauge(value, goal: goal, color: color) }
        }
        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        .accessibilityElement(children: .ignore).accessibilityLabel(title)
        .accessibilityValue(value.map { "\($0) 大卡" } ?? "暂无读数")
    }

    private func gauge(_ amount: Int?, goal: Int?, color: Color) -> some View {
        let fraction = EnergyProgress(consumed: amount, goal: goal ?? 0).fraction
        return GeometryReader { proxy in
            let count = max(1, Int(proxy.size.width / 8))
            HStack(spacing: 2) {
                ForEach(0..<count, id: \.self) { i in
                    Capsule().fill(i < Int(((fraction ?? 0) * Double(count)).rounded()) ?
                                   color : Color.secondary.opacity(0.18))
                }
            }
        }
        .frame(height: 9).accessibilityHidden(true)
    }

    private struct MetricLabel: LabelStyle {
        let color: Color
        func makeBody(configuration: Configuration) -> some View {
            HStack(spacing: 7) {
                configuration.icon.foregroundStyle(color)
                configuration.title.font(.subheadline.weight(.semibold))
            }
        }
    }
}
