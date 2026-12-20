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

    static func intakeRoute(for date: Date, isToday: Bool) -> PhoneRoute {
        isToday ? .meals : .mealDay(date)
    }

    var body: some View {
        let stacked = size >= .xxLarge
        let layout = stacked ? AnyLayout(VStackLayout(spacing: 16)) : AnyLayout(HStackLayout(alignment: .top, spacing: 14))
        VStack(spacing: 14) {
            layout {
                NavigationLink(value: PhoneRoute.training) {
                    reading("运动消耗", symbol: "flame.fill", value: day.energy,
                            goal: session.hasGoals ? session.goals.calories : nil, color: Palette.honey)
                }
                .accessibilityIdentifier("healthTraining")
                .accessibilityHint("打开训练工具和身体指标")
                if !stacked { Divider().frame(height: 76) }
                NavigationLink(value: Self.intakeRoute(for: day.date, isToday: today)) {
                    reading(day.incomplete ? "已统计摄入" : "饮食摄入", symbol: "fork.knife",
                            value: day.intake, goal: session.food.goal, color: Self.berry,
                            showsProgress: (session.food.goal ?? 0) > 0)
                }
                .accessibilityIdentifier("healthNutrition")
                .accessibilityHint(today ? "打开今日饮食、菜谱和排餐" : "查看当天摄入和各餐热量")
            }
            if day.energy != nil {
                let sources = [day.watchEnergy.map { "手表 \($0) 大卡" },
                               day.additionalEnergy.map { "额外运动 \($0) 大卡" }]
                Text(sources.compactMap { $0 }.joined(separator: " · "))
                    .font(.footnote).monospacedDigit().foregroundStyle(Palette.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("healthEnergySources")
            }
            Divider()
            Button(action: waterPlan) {
                VStack(spacing: 8) {
                    layout {
                        HStack(spacing: 8) {
                            WaterGlass(amount: day.water ?? 0, plan: session.waterPlan, showsLevel: day.water != nil)
                            Text("饮水").font(.headline)
                        }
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
            .disabled(!today && day.water == nil)
            .accessibilityLabel(today ? "饮水计划" : "当天饮水")
            .accessibilityValue((day.water.map(String.init) ?? "未记录") + (day.water == nil ? "" : " 毫升"))
            .accessibilityIdentifier("healthWater")
        }
        .buttonStyle(.plain).healthGroup()
    }

    private func reading(_ title: String, symbol: String, value: Int?, goal: Int?, color: Color,
                         showsProgress: Bool = true) -> some View {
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
            if today && showsProgress { gauge(value, goal: goal, color: color) }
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
