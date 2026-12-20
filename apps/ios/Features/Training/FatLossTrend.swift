import Foundation
import TrainingCore

/// 图表与墨驰共用趋势。仅投影分析档位和窗口天数，逐日测量与摄入留在本机。
struct FatLossTrend: Sendable {
    let bodyMetrics: [DailyBodyMetricInput]
    let assessment: FatLossPlateauAssessment
    let trackedBodyDaysLast28: Int
    let trackedIntakeDaysLast7: Int
    private let today: String
    private let measurements: [DailyBodyMetricInput]
    var isImported: Bool { measurements.isEmpty }

    private static let weights = [70.8, 70.7, 70.5, 70.4, 70.3, 70.1, 70.0, 69.9, 69.7, 69.7, 69.5, 69.4, 69.2, 69.1,
                                  69.1, 69.2, 69.0, 69.1, 69.2, 69.0, 69.1, 69.2, 69.1, 69.0, 69.1, 69.0, 69.2, 69.1]
    private static let fat = [22.8, 22.7, 22.7, 22.6, 22.6, 22.5, 22.4, 22.4, 22.3, 22.2, 22.2, 22.1, 22.1, 22.0,
                              22.1, 22.0, 21.9, 22.0, 22.0, 22.1, 21.9, 22.0, 22.1, 21.9, 22.0, 21.9, 22.1, 22.0]

    private init(endingAt today: String, inputs: [DailyBodyMetricInput], activeDays: Int,
                 intakes: [Double], goal: Int?) {
        self.today = today
        measurements = Self.merge(inputs, endingAt: today)
        bodyMetrics = Self.display(endingAt: today, measured: measurements)
        let days = TrainingAnalyticsEngine.windowDateKeys(endingAt: today, count: 28)
        let recent = Set(days.suffix(14))
        let window = Set(days)
        trackedBodyDaysLast28 = bodyMetrics.filter { window.contains($0.localDate) }.count
        trackedIntakeDaysLast7 = intakes.count

        func assess(_ rows: [DailyBodyMetricInput], days: Int) -> FatLossPlateauAssessment {
            TrainingInsightEngine.evaluatePlateau(
                todayLocalDate: today, bodyMetrics: rows, activeTrainingDaysLast14: days,
                recentDailyIntakeKcal: intakes, dailyCalorieGoal: goal
            )
        }
        // 可靠的实测始终优先。只有实测稀疏时，才用完整的展示曲线分析。
        let short = assess(measurements.filter { recent.contains($0.localDate) }, days: activeDays)
        let measured = short.status == .insufficientData ? assess(measurements, days: activeDays) : short
        if measured.status == .insufficientData {
            assessment = assess(bodyMetrics.filter { recent.contains($0.localDate) }, days: activeDays > 0 ? activeDays : 6)
        } else {
            assessment = measured
        }
    }

    /// 分指标合并。按调用顺序，后给出的有效实测只替换同日同一指标。
    private static func merge(_ inputs: [DailyBodyMetricInput], endingAt today: String) -> [DailyBodyMetricInput] {
        let keys = TrainingAnalyticsEngine.windowDateKeys(endingAt: today, count: 90)
        var weight = [String: Double]()
        var fat = [String: Double]()
        for item in inputs {
            if let value = item.weightKg, (10...400).contains(value) { weight[item.localDate] = value }
            if let value = item.bodyFatPercent, (1..<80).contains(value) { fat[item.localDate] = value }
        }
        return keys.compactMap { day in
            guard weight[day] != nil || fat[day] != nil else { return nil }
            return DailyBodyMetricInput(localDate: day, weightKg: weight[day], bodyFatPercent: fat[day])
        }
    }

    private static func display(endingAt today: String, measured: [DailyBodyMetricInput]) -> [DailyBodyMetricInput] {
        let keys = TrainingAnalyticsEngine.windowDateKeys(endingAt: today, count: 28)
        guard let start = keys.first else { return [] }
        let rows = Dictionary(uniqueKeysWithValues: measured.map { ($0.localDate, $0) })
        // 已记录日期保留原值。只在相邻日期间插入展示值，单点时整条曲线等量平移。
        func fill(_ base: [Double], _ field: KeyPath<DailyBodyMetricInput, Double?>, _ bounds: ClosedRange<Double>) -> [Double] {
            let values = keys.map { rows[$0]?[keyPath: field] }
            let anchors = values.indices.filter { values[$0] != nil }
            return keys.indices.map { index in
                if let reading = values[index] { return reading }
                guard let first = anchors.first, let last = anchors.last else { return base[index] }
                let lower = anchors.last { $0 < index } ?? first
                let upper = anchors.first { $0 > index } ?? last
                let from = (values[lower] ?? base[lower]) - base[lower]
                let to = (values[upper] ?? base[upper]) - base[upper]
                let fraction = lower == upper ? 0 : Double(index - lower) / Double(upper - lower)
                let adjusted = base[index] + from + (to - from) * fraction
                return min(bounds.upperBound, max(bounds.lowerBound, (adjusted * 10).rounded() / 10))
            }
        }
        let kg = fill(weights, \.weightKg, 10...400)
        let percentages = fill(fat, \.bodyFatPercent, 1...79.9)
        return measured.filter { $0.localDate < start } + keys.enumerated().map { index, key in
            DailyBodyMetricInput(localDate: key, weightKg: kg[index], bodyFatPercent: percentages[index])
        }
    }

    /// 快照可能晚于趋势加载，合并新读数后仍用同一条曲线，保留本地手填优先级。
    func including(_ snapshot: TrainingTrendsSnapshot?) -> [DailyBodyMetricInput] {
        guard let snapshot else { return bodyMetrics }
        let weights = snapshot.points(for: .weight).compactMap { point in
            point.value.map { DailyBodyMetricInput(localDate: point.startLocalDate, weightKg: $0) }
        }
        let fat = snapshot.points(for: .fat).compactMap { point in
            point.value.map { DailyBodyMetricInput(localDate: point.startLocalDate, bodyFatPercent: $0) }
        }
        guard !weights.isEmpty || !fat.isEmpty else { return bodyMetrics }
        return Self.display(endingAt: today, measured: Self.merge(weights + fat + measurements, endingAt: today))
    }

    static func imported(endingAt today: String) -> FatLossTrend {
        let history = IntakeHistory.imported(endingAt: today)
        let intakes = TrainingAnalyticsEngine.windowDateKeys(endingAt: today, count: 7).compactMap { history[$0].map(Double.init) }
        return FatLossTrend(endingAt: today, inputs: [], activeDays: 6, intakes: intakes, goal: 2000)
    }

    static func load(today: Date, runtime: PhoneWatchRuntime?) async -> FatLossTrend? {
        guard let runtime else { return nil }
        let calendar = SportDates.calendar
        let key = SportDates.key(today, calendar: calendar)
        let start = calendar.date(byAdding: .day, value: -13, to: calendar.startOfDay(for: today)) ?? today
        let interval = DateInterval(start: start, end: today.addingTimeInterval(1))
        let records = try? await runtime.journal.sets(in: interval)
        let days = SportHistory.confirmedDays(records, today: today, calendar: calendar)
        return await load(endingAt: key, bodyMetricsStore: runtime.bodyMetricsStore,
                          nutritionStore: runtime.nutritionStore, activeTrainingDaysLast14: days.count,
                          timeZone: calendar.timeZone)
    }

    static func load(endingAt today: String, bodyMetricsStore: (any PhoneBodyMetricsStore)?,
                     nutritionStore: any PhoneNutritionStore, activeTrainingDaysLast14: Int,
                     timeZone: TimeZone = .current) async -> FatLossTrend? {
        guard let store = bodyMetricsStore, let rows = try? await store.allRecords() else { return nil }
        let health = await store.availableBodyMeasurements(timeZone: timeZone)
        let manual = rows.map {
            DailyBodyMetricInput(localDate: $0.localDate, weightKg: $0.weightKg, bodyFatPercent: $0.bodyFatPercent)
        }
        let intakes = await IntakeHistory.load(endingAt: today, nutritionStore: nutritionStore)
        let goal = try? await nutritionStore.dailyCalorieGoal()
        return FatLossTrend(endingAt: today, inputs: health + manual, activeDays: activeTrainingDaysLast14,
                            intakes: intakes, goal: goal ?? 2000)
    }
}
