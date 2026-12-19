import Charts
import SwiftUI

struct EnergyChart: View {
    let days: [HealthDiary.Day]
    var compact = false
    var selected: Date?

    private var ticks: [String] {
        let stride = max(1, Int(ceil(Double(days.count) / 7)))
        return Swift.stride(from: days.count - 1, through: 0, by: -stride).reversed().map { days[$0].shortDate }
    }

    var body: some View {
        if days.contains(where: \.hasEnergyReading) {
            // 跨月或更换时间范围时重建分类轴，避免旧日期的柱形参与新坐标系的过渡。
            chart.id(days.first?.date)
        } else {
            Label("暂无能量记录", systemImage: "chart.bar")
                .font(.subheadline).foregroundStyle(Palette.muted)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var chart: some View {
        Chart {
            ForEach(days) { day in
                if let value = day.energy {
                    BarMark(x: .value("日期", day.shortDate), y: .value("消耗", value))
                        .position(by: .value("指标", "运动消耗"))
                        .foregroundStyle(Palette.honey).cornerRadius(4)
                        .opacity(selected == nil || selected == day.date ? 1 : 0.56)
                }
                if let value = day.intake {
                    BarMark(x: .value("日期", day.shortDate), y: .value("摄入", value))
                        .position(by: .value("指标", "饮食摄入"))
                        .foregroundStyle(HealthMetrics.berry).cornerRadius(4)
                        .opacity(selected == nil || selected == day.date ? 1 : 0.56)
                }
            }
        }
        .chartXScale(domain: days.map(\.shortDate))
        .chartXAxis {
            AxisMarks(values: ticks) { value in
                if let date = value.as(String.self) {
                    AxisValueLabel(centered: true) {
                        Text(date)
                            .font(.caption2).foregroundStyle(Palette.muted)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: compact ? 3 : 4)) {
                AxisGridLine()
                AxisValueLabel()
            }
        }
        .accessibilityHidden(true)
    }
}

struct HealthTrendsView: View {
    let diary: HealthDiary
    let end: Date
    let today: Date
    let records: [SavedSet]?
    @State private var range = 7
    @State private var selection: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let days = diary.series(range, ending: end)
        let active = days.first { $0.shortDate == selection }?.date ?? days.last?.date
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                Picker("时间范围", selection: $range) {
                    ForEach([7, 30, 90], id: \.self) { length in Text("\(length) 天").tag(length) }
                }
                .adaptiveSegments(size).onChange(of: range) { selection = nil }
                .accessibilityIdentifier("healthRange")
                VStack(alignment: .leading, spacing: 12) {
                    Text("能量对照").font(.title3.bold())
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 14) { legend }
                        VStack(alignment: .leading) { legend }
                    }
                    EnergyChart(days: days, selected: active)
                        .chartXSelection(value: $selection)
                        .frame(height: 190).animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: selection)
                }
                .healthGroup()
                VStack(alignment: .leading, spacing: 0) {
                    Text("每日明细").font(.title3.bold()).padding(.bottom, 12)
                    if size < .xxLarge {
                        HStack(spacing: 4) {
                            Text("日期").frame(width: 54, alignment: .leading)
                            ForEach(["消耗(大卡)", "摄入(大卡)", "饮水(mL)"], id: \.self) { title in
                                Text(title).frame(maxWidth: .infinity, alignment: .trailing)
                            }
                        }
                        .font(.caption).foregroundStyle(Palette.muted).padding(.vertical, 6)
                    }
                    dailyRows(days, active: active)
                }
                .healthGroup()
                SportTrends(today: today, records: records, compact: false)
            }
            .padding(16)
        }
        .navigationTitle("趋势").background(Palette.homeCanvas.ignoresSafeArea())
    }

    @ViewBuilder private var legend: some View {
        Label { Text("运动消耗") } icon: { Image(systemName: "flame.fill").foregroundStyle(Palette.honey) }
        Label { Text("饮食摄入") } icon: { Image(systemName: "fork.knife").foregroundStyle(HealthMetrics.berry) }
        Text("大卡").foregroundStyle(Palette.muted)
    }

    private func energy(_ value: Int?) -> String { value.map { "\($0) 大卡" } ?? "未记录" }
    private func water(_ value: Int?) -> String { value.map { "\($0) 毫升" } ?? "未记录" }

    private func dailyRows(_ days: [HealthDiary.Day], active: Date?) -> some View {
        ForEach(Array(days.indices.reversed()), id: \.self) { offset in
            let day = days[offset]
            let selected = day.date == active
            let title = "\(SportDates.dateLabel(day.date))，消耗 \(energy(day.energy))，摄入 \(energy(day.intake))，饮水 \(water(day.water))"
            Divider()
            Button { selection = day.shortDate } label: { row(day, selected: selected) }
                .buttonStyle(.plain)
                .accessibilityLabel(title)
                .accessibilityIdentifier("healthRow.\(offset)")
                .accessibilityAddTraits(selected ? .isSelected : [])
        }
    }

    private func row(_ day: HealthDiary.Day, selected: Bool) -> some View {
        Group {
            if size >= .xxLarge {
                VStack(alignment: .leading) {
                    Text(SportDates.dateLabel(day.date)).bold()
                    Text("消耗 " + energy(day.energy))
                    Text("摄入 " + energy(day.intake))
                    Text("饮水 " + water(day.water))
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8)
            } else {
                HStack(spacing: 4) {
                    Text(day.shortDate)
                        .frame(width: 54, alignment: .leading)
                    Text(day.energy.map(String.init) ?? "—").frame(maxWidth: .infinity, alignment: .trailing)
                    Text(day.intake.map(String.init) ?? "—").frame(maxWidth: .infinity, alignment: .trailing)
                    Text(day.water.map(String.init) ?? "—").frame(maxWidth: .infinity, alignment: .trailing)
                }.font(.subheadline).lineLimit(1).minimumScaleFactor(0.75)
            }
        }
        .fontWeight(selected ? .bold : .regular).monospacedDigit()
        .frame(minHeight: 44).background(selected ? Palette.sun.opacity(0.19) : .clear, in: .rect(cornerRadius: 10))
        .contentShape(Rectangle())
    }
}
