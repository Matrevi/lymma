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

struct HealthTrendsView: View {
    let diary: HealthDiary
    let end: Date
    let today: Date
    let records: [SavedSet]?
    @Environment(FrontendSession.self) private var session
    @Environment(\.phoneRuntime) private var runtime
    @State private var range = 7
    @State private var selection: String?
    @State private var liveBodySnapshot: TrainingTrendsSnapshot?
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
                PlateauCurveCard(
                    today: today,
                    realWeightPoints: realWeightPoints30d,
                    aiNote: session.aiPlateauAnalysisNote
                )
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
        .task(id: SportDates.key(today)) {
            guard !session.previewContent, let runtime else {
                liveBodySnapshot = nil
                return
            }
            liveBodySnapshot = try? await runtime.analytics.trends(today: today, windowDays: 30)
        }
    }

    private var realWeightPoints30d: [PlateauCurvePoint] {
        guard let snap = liveBodySnapshot else { return [] }
        let raw = snap.points(for: .weight)
        let valid = raw.enumerated().compactMap { idx, pt -> PlateauCurvePoint? in
            guard let val = pt.value else { return nil }
            return PlateauCurvePoint(dayIndex: idx + 1, label: "D\(idx + 1)", weightKg: val, phase: .measured)
        }
        return valid.count >= 4 ? valid : []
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

// MARK: - 减脂平台期趋势曲线（健康 -> 趋势模块）

struct PlateauCurvePoint: Identifiable, Equatable {
    enum Phase: String {
        case drop = "前期下降"
        case plateau = "平台横盘期"
        case breakthrough = "破局预期"
        case measured = "实测曲线"
    }

    let dayIndex: Int
    let label: String
    let weightKg: Double
    let phase: Phase
    var id: Int { dayIndex }
}

enum PlateauCurveBuilder {
    /// 生成一段符合减脂平台期特征的 28 天典型曲线：
    /// 第 1–10 天稳步下降 -> 第 11–24 天横盘平台期（±0.15 kg 小幅波动）-> 第 25–28 天破局后温和回落。
    static func referenceCurve(baselineKg: Double = 69.1) -> [PlateauCurvePoint] {
        let offsets: [(Int, Double, PlateauCurvePoint.Phase)] = [
            (1, 1.7, .drop), (2, 1.5, .drop), (3, 1.3, .drop), (4, 1.2, .drop), (5, 0.9, .drop),
            (6, 0.8, .drop), (7, 0.6, .drop), (8, 0.4, .drop), (9, 0.2, .drop), (10, 0.1, .drop),
            (11, 0.0, .plateau), (12, 0.1, .plateau), (13, -0.1, .plateau), (14, 0.0, .plateau),
            (15, 0.1, .plateau), (16, 0.0, .plateau), (17, -0.1, .plateau), (18, 0.1, .plateau),
            (19, 0.0, .plateau), (20, -0.05, .plateau), (21, 0.05, .plateau), (22, 0.0, .plateau),
            (23, -0.05, .plateau), (24, 0.0, .plateau),
            (25, -0.2, .breakthrough), (26, -0.35, .breakthrough), (27, -0.5, .breakthrough), (28, -0.7, .breakthrough)
        ]
        return offsets.map { day, delta, phase in
            PlateauCurvePoint(
                dayIndex: day,
                label: "第\(day)天",
                weightKg: ((baselineKg + delta) * 10).rounded() / 10,
                phase: phase
            )
        }
    }
}

private struct PlateauCurveCard: View {
    let today: Date
    let realWeightPoints: [PlateauCurvePoint]
    let aiNote: String?

    private var isRealData: Bool { !realWeightPoints.isEmpty }
    private var series: [PlateauCurvePoint] {
        isRealData ? realWeightPoints : PlateauCurveBuilder.referenceCurve()
    }
    private var yDomain: ClosedRange<Double> {
        let values = series.map(\.weightKg)
        let low = (values.min() ?? 68.0) - 0.5
        let high = (values.max() ?? 71.0) + 0.5
        return low...high
    }
    private var plateauBandRange: ClosedRange<Int> {
        if isRealData {
            let midStart = max(1, (series.first?.dayIndex ?? 1) + (series.count / 3))
            let midEnd = series.last?.dayIndex ?? midStart
            return midStart...max(midStart, midEnd)
        }
        return 11...24
    }
    private var plateauBaseline: Double {
        let inBand = series.filter { plateauBandRange.contains($0.dayIndex) }.map(\.weightKg)
        guard !inBand.isEmpty else { return series.last?.weightKg ?? 69.1 }
        return inBand.reduce(0, +) / Double(inBand.count)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Label("减脂平台期曲线", systemImage: "waveform.path.ecg")
                    .font(.title3.bold())
                Spacer(minLength: 4)
                Text(isRealData ? "实测趋势" : "平台期模型曲线")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isRealData ? Palette.success : .orange)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background((isRealData ? Palette.success : Color.orange).opacity(0.14), in: Capsule())
            }

            Chart {
                RectangleMark(
                    xStart: .value("平台起点", plateauBandRange.lowerBound),
                    xEnd: .value("平台终点", plateauBandRange.upperBound),
                    yStart: .value("下界", yDomain.lowerBound),
                    yEnd: .value("上界", yDomain.upperBound)
                )
                .foregroundStyle(Color.orange.opacity(0.12))

                RuleMark(y: .value("平台均值", plateauBaseline))
                    .foregroundStyle(Color.orange.opacity(0.65))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))

                ForEach(series.filter { $0.phase != .breakthrough }) { pt in
                    AreaMark(
                        x: .value("天数", pt.dayIndex),
                        yStart: .value("基线", yDomain.lowerBound),
                        yEnd: .value("体重", pt.weightKg)
                    )
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color.orange.opacity(0.24), Color.orange.opacity(0.02)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    LineMark(
                        x: .value("天数", pt.dayIndex),
                        y: .value("体重", pt.weightKg)
                    )
                    .interpolationMethod(.catmullRom)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .foregroundStyle(Color.orange)
                }

                if !isRealData {
                    let tail = series.filter { $0.dayIndex >= 24 }
                    ForEach(tail) { pt in
                        LineMark(
                            x: .value("天数", pt.dayIndex),
                            y: .value("体重", pt.weightKg),
                            series: .value("段", "破局预期")
                        )
                        .interpolationMethod(.catmullRom)
                        .lineStyle(StrokeStyle(lineWidth: 2.2, dash: [5, 4]))
                        .foregroundStyle(Palette.success)
                    }
                }
            }
            .chartYScale(domain: yDomain)
            .chartXAxis {
                AxisMarks(values: [1, 7, 14, 21, 28]) { val in
                    if let d = val.as(Int.self) {
                        AxisValueLabel {
                            Text("D\(d)").font(.caption2).foregroundStyle(Palette.muted)
                        }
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

            HStack(spacing: 14) {
                Label("前期下降", systemImage: "arrow.down.right")
                    .foregroundStyle(Palette.muted)
                Label("平台横盘带（14天）", systemImage: "rectangle.fill")
                    .foregroundStyle(.orange)
                if !isRealData {
                    Label("破局预期", systemImage: "sparkles")
                        .foregroundStyle(Palette.success)
                }
            }
            .font(.caption)

            Text(
                aiNote
                    ?? (isRealData
                        ? "基于你近 30 天实测体重绘制，橙色区间标出近期波动趋平的平台窗口。"
                        : "示意展示典型减脂平台期（前 10 天下降 → 中间 14 天横盘 → 调整热量/NEAT 后继续下降），连续记录 4 天以上体重后自动切换为你的实测曲线。")
            )
            .font(.caption)
            .foregroundStyle(Palette.muted)
            .fixedSize(horizontal: false, vertical: true)
        }
        .healthGroup()
        .accessibilityIdentifier("healthPlateauCurveCard")
    }
}
