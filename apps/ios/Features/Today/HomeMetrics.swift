import SwiftUI

struct EnergyLine: View {
    let progress: EnergyProgress
    let weather: LocalWeather?
    let stacked: Bool
    var showGoal = true
    var showWeather = true
    @ScaledMetric(relativeTo: .headline) private var weatherWidth: CGFloat = 106

    private var current: String { progress.consumed.map(String.init) ?? "—" }

    private var reading: some View {
        let amount = Text(current).font(.system(.largeTitle, design: .rounded, weight: .bold))
        let goal = Text(verbatim: showGoal ? "/\(progress.goal) 大卡" : " 大卡").font(.headline.weight(.medium))
            .foregroundStyle(Palette.muted)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: "flame.fill").font(.title)
                    .foregroundStyle(.linearGradient(colors: [Palette.sun, Palette.honey],
                                                     startPoint: .top, endPoint: .bottom))
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                ViewThatFits(in: .horizontal) {
                    Text("\(amount)\(goal)").fixedSize()
                    VStack(alignment: .leading, spacing: 2) {
                        amount
                        goal
                    }
                    .lineLimit(1).minimumScaleFactor(0.5)
                }
                .monospacedDigit()
                .rollingNumber(progress.consumed)
            }
            CalorieGauge(fraction: showGoal ? progress.fraction : nil)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel((progress.consumed == nil ? "今日消耗暂无读数" : "已消耗\(current)大卡")
                            + (showGoal ? "，目标\(progress.goal)大卡" : ""))
        .accessibilityAddTraits(.isStaticText)
        .accessibilityIdentifier("energyReading")
    }

    var body: some View {
        let separate = stacked || current.count + String(progress.goal).count > 7
        let layout = separate ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) :
            AnyLayout(HStackLayout(spacing: 16))
        layout {
            reading
            if showWeather {
                if !separate { Divider().frame(height: 38) }
                HStack(spacing: 6) {
                    Image(systemName: weather?.condition.symbol ?? "thermometer.medium")
                        .font(.title)
                        .foregroundStyle(weather?.condition == .sunny ? Palette.sun : Color.primary)
                        .frame(minWidth: 34)
                    Text(weather?.degrees ?? "—°").font(.system(.title2, design: .rounded, weight: .bold)).monospacedDigit()
                    if let weather { Text(weather.condition.rawValue).font(.headline) }
                }
                .frame(minWidth: separate ? nil : weatherWidth, alignment: .leading)
                .fixedSize(horizontal: !separate, vertical: true)
                .contentShape(Rectangle())
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(weather?.spokenValue ?? "暂无天气")
                .accessibilityIdentifier("todayWeather")
            }
        }
        .padding(.vertical, separate ? 12 : 4)
    }
}

/// 用同一把刻度尺裁切进度，未满目标时不向上取整。
private struct CalorieGauge: View {
    let fraction: Double?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        Color.secondary.opacity(contrast == .increased ? 0.45 : 0.24)
            .overlay {
                LinearGradient(colors: [Palette.honey, Palette.sun], startPoint: .leading, endPoint: .trailing)
                    .mask {
                        Rectangle().scaleEffect(x: fraction ?? 0, anchor: .leading)
                            .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: fraction)
                    }
            }
            .mask {
                HStack(spacing: 2) {
                    ForEach(0..<30, id: \.self) { _ in Capsule() }
                }
            }
            .frame(height: 8)
    }
}

struct WeekLine: View {
    let progress: WeekProgress?
    let goals: TrainingGoals?
    let stacked: Bool
    @ScaledMetric(relativeTo: .body) private var countWidth: CGFloat = 104

    private var spokenValue: String {
        guard let progress else { return "本周训练天数未知" }
        let dates = progress.weekdays.filter(\.trained).map { "周" + $0.title }
        let cycle = goals.map { ["目标\($0.days)天", $0.split.rawValue, progress.focus.rawValue] } ?? []
        return (["本周已训练\(progress.days)天"] + cycle + dates).joined(separator: "，")
    }

    var body: some View {
        let days = progress.map { String($0.days) } ?? "—"
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) :
            AnyLayout(HStackLayout(spacing: 16))
        layout {
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                Text("本周").font(.body).foregroundStyle(Palette.muted)
                let amount = Text(days).font(.system(.title, design: .rounded, weight: .bold))
                let target = Text(verbatim: (goals.map { "/\($0.days)" } ?? "") + " 天")
                    .font(.headline.weight(.medium)).foregroundStyle(Palette.muted)
                Text("\(amount)\(target)").monospacedDigit().rollingNumber(progress?.days)
            }
            .frame(minWidth: stacked ? nil : countWidth, alignment: .leading)
            .fixedSize(horizontal: !stacked, vertical: true)
            if let progress {
                HStack(spacing: 0) {
                    ForEach(progress.weekdays, id: \.title) { day in
                        VStack(spacing: 5) {
                            Text(day.title).font(.subheadline.weight(day.isToday ? .bold : .medium))
                                .foregroundStyle(day.isToday ? Color.primary : Palette.muted)
                            ZStack {
                                if day.trained {
                                    Image(systemName: "checkmark.circle.fill")
                                        .symbolRenderingMode(.palette)
                                        .foregroundStyle(Palette.ink, Palette.sun)
                                        .font(.system(size: 14, weight: .bold))
                                } else if !day.isToday {
                                    Circle().fill(Color.secondary.opacity(0.5)).frame(width: 6, height: 6)
                                }
                                if day.isToday {
                                    let size: CGFloat = day.trained ? 18 : 11
                                    Circle().stroke(Palette.honey, lineWidth: 2).frame(width: size, height: size)
                                }
                            }
                            .frame(height: 16)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, stacked ? 12 : 0)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenValue)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityIdentifier("weeklyProgress")
    }
}
