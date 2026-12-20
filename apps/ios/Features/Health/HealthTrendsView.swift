import Charts
import SwiftUI
import TrainingCore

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

private struct WaterChart: View {
    let days: [HealthDiary.Day]
    @Binding var selection: String?

    private var ticks: [String] {
        let step = max(1, Int(ceil(Double(days.count) / 7)))
        return stride(from: days.count - 1, through: 0, by: -step).reversed().map { days[$0].shortDate }
    }

    var body: some View {
        let active = days.first { $0.shortDate == selection } ?? days.last
        VStack(alignment: .leading, spacing: 10) {
            Text("饮水量").font(.title3.bold()).accessibilityAddTraits(.isHeader)
            if let active {
                let value = active.water.map { "\($0) 毫升" } ?? "未记录"
                Text("\(SportDates.dateLabel(active.date)) · \(value)")
                    .font(.subheadline.weight(.medium)).monospacedDigit()
                    .accessibilityIdentifier("waterChartValue")
            }
            Chart {
                ForEach(days) { day in
                    if let value = day.water {
                        BarMark(x: .value("日期", day.shortDate), y: .value("毫升", value))
                            .foregroundStyle(Color.blue).cornerRadius(4)
                            .opacity(active?.date == day.date ? 1 : 0.56)
                    }
                }
            }
            .chartXScale(domain: days.map(\.shortDate))
            .chartXAxis {
                AxisMarks(values: ticks) { value in
                    if let date = value.as(String.self) {
                        AxisValueLabel(centered: true) { Text(date).font(.caption2) }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) {
                    AxisGridLine()
                    AxisValueLabel()
                }
            }
            .chartXSelection(value: $selection)
            .frame(height: 132)
            .id(days.first?.date)
            .accessibilityHidden(true)
        }
        .healthGroup()
    }
}

struct HealthTrendsView: View {
    let diary: HealthDiary
    let end: Date
    let today: Date
    let records: [SavedSet]?
    @Environment(FrontendSession.self) private var session
    @Environment(\.phoneRuntime) private var runtime
    @State private var range = 7
    @State private var selection: String?
    @State private var fatLossTrend: FatLossTrend?
    @State private var refresh = UUID()
    @State private var loading = true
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
                if days.contains(where: { $0.water != nil }) {
                    WaterChart(days: days, selection: $selection)
                }
                if let fatLossTrend {
                    PlateauCurveCard(today: today, trend: fatLossTrend)
                } else if loading {
                    ProgressView("正在读取减脂趋势")
                } else {
                    Text("暂时无法读取减脂趋势。").foregroundStyle(Palette.muted).healthGroup()
                }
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
                SportTrends(today: today, records: records, compact: false, sharedTrend: fatLossTrend,
                            onMeasurement: { refresh = UUID() })
            }
            .padding(16)
        }
        .navigationTitle("趋势").background(Palette.homeCanvas.ignoresSafeArea())
        .task(id: "\(SportDates.key(today))-\(refresh)") {
            loading = true
            fatLossTrend = nil
            let trend = session.previewContent
                ? FatLossTrend.imported(endingAt: SportDates.key(today))
                : await FatLossTrend.load(today: today, runtime: runtime)
            guard !Task.isCancelled else { return }
            fatLossTrend = trend
            loading = false
        }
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
            if selection == day.shortDate {
                let intake = diary.intakeHistory.day(day.date)
                if !intake.portions.isEmpty {
                    VStack(spacing: 0) { IntakeBreakdown(intake: intake) }
                        .padding(.horizontal, 10)
                        .background(Palette.homeCanvas, in: .rect(cornerRadius: 12))
                }
            }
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

// MARK: - 减脂平台期趋势曲线（健康 -> 趋势模块）

struct PlateauCurveCard: View {
    struct Point: Identifiable {
        let id: Int
        let weight: Double
    }

    let today: Date
    let trend: FatLossTrend
    @Environment(FrontendSession.self) private var session
    @Environment(\.dynamicTypeSize) private var size

    private var keys: [String] {
        TrainingAnalyticsEngine.windowDateKeys(endingAt: SportDates.key(today), count: 28)
    }

    var series: [Point] {
        let values = Dictionary(trend.bodyMetrics.compactMap { metric in
            metric.weightKg.map { (metric.localDate, $0) }
        }, uniquingKeysWith: { _, last in last })
        return keys.enumerated().compactMap { index, key in
            values[key].map { Point(id: index + 1, weight: $0) }
        }
    }

    var plateauStart: Int? {
        guard trend.assessment.status == .suspectedPlateau else { return nil }
        let recent = series.filter { $0.id >= 15 }
        guard recent.count >= 4, let first = recent.first, let last = recent.last,
              last.id - first.id >= 10 else { return nil }
        return first.id
    }

    var body: some View {
        let points = series
        let status = trend.assessment.status
        let tint: Color = status == .suspectedPlateau ? .orange : Palette.muted
        let layout = size >= .xxLarge ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
        VStack(alignment: .leading, spacing: 12) {
            layout {
                Text("近 28 天减脂趋势").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                if size < .xxLarge { Spacer(minLength: 4) }
                Text(status.displayBadge).font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 9).padding(.vertical, 4)
                    .background(tint.opacity(0.15), in: Capsule())
            }
            if let first = points.first, let last = points.last {
                let start = first.weight.formatted(.number.precision(.fractionLength(1)))
                let end = last.weight.formatted(.number.precision(.fractionLength(1)))
                Text(first.id == last.id ? "体重 \(end) kg" : "体重 \(start) → \(end) kg")
                    .font(.headline).monospacedDigit()
                chart(points)
                if let boundary = plateauStart {
                    let weights = points.filter { $0.id >= boundary }.map(\.weight)
                    if let low = weights.min(), let high = weights.max() {
                        Text("近两周体重在 \(low, specifier: "%.1f") 至 \(high, specifier: "%.1f") kg 之间波动。")
                            .font(.subheadline)
                    }
                }
            }
            Text(trend.assessment.headline).font(.subheadline)
                .foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
            Button { session.conversation.askMochi(MochiConversation.plateauPrompt) } label: {
                Label("问墨驰减脂趋势", systemImage: "sparkles")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Palette.ink)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .actionSurface(in: Capsule(), tint: Palette.sun, interactive: true)
            }.buttonStyle(.plain).accessibilityIdentifier("askMochiPlateau")
        }
        .healthGroup()
        .accessibilityIdentifier("healthPlateauCurveCard")
    }

    private func chart(_ points: [Point]) -> some View {
        let labels = keys
        let weights = points.map(\.weight)
        let domain = ((weights.min() ?? 0) - 0.3)...((weights.max() ?? 0) + 0.3)
        let boundary = plateauStart
        return Chart {
            if let boundary {
                RectangleMark(xStart: .value("平台开始", boundary), xEnd: .value("今天", 28))
                    .foregroundStyle(Color.orange.opacity(0.13))
            }
            ForEach(points) { point in
                LineMark(x: .value("天数", point.id), y: .value("体重", point.weight))
                    .foregroundStyle(Palette.honey)
                    .symbol(.circle)
                    .symbolSize(16)
                    .accessibilityLabel(String(labels[point.id - 1].suffix(5)))
                    .accessibilityValue("\(point.weight, specifier: "%.1f") 千克")
            }
        }
        .chartXScale(domain: 1...28)
        .chartYScale(domain: domain)
        .chartXAxis {
            AxisMarks(values: [1, 7, 14, 21, 28]) { value in
                if let day = value.as(Int.self), labels.indices.contains(day - 1) {
                    AxisValueLabel { Text(String(labels[day - 1].suffix(5))).font(.caption2) }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) {
                AxisGridLine()
                AxisValueLabel()
            }
        }
        .frame(height: 175)
    }
}
