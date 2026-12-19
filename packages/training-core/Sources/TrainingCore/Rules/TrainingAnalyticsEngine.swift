import Foundation

/// 运动历史趋势 6 项核心指标（对齐 v3 `SportMetric`）。
public enum SportTrendMetric: String, CaseIterable, Codable, Sendable, Equatable, Hashable {
    case weight = "weight"
    case fat = "fat"
    case duration = "duration"
    case volume = "volume"
    case days = "days"
    case reps = "reps"

    public var isBody: Bool {
        self == .weight || self == .fat
    }

    public var displayTitle: String {
        switch self {
        case .weight: return "体重"
        case .fat: return "体脂率"
        case .duration: return "训练时长"
        case .volume: return "负重训练量"
        case .days: return "训练天数"
        case .reps: return "动作次数"
        }
    }

    public var unit: String {
        switch self {
        case .weight: return "kg"
        case .fat: return "%"
        case .duration: return "分钟"
        case .volume: return "kg·次"
        case .days: return "天"
        case .reps: return "次"
        }
    }
}

/// 趋势图表单个时间桶读数（缺测严格为 `nil`，绝不填零）。
public struct SportTrendPoint: Identifiable, Sendable, Codable, Equatable {
    public let id: Int
    public let startLocalDate: String
    public let endLocalDate: String
    public let value: Double?

    public init(id: Int, startLocalDate: String, endLocalDate: String, value: Double?) {
        self.id = id
        self.startLocalDate = startLocalDate
        self.endLocalDate = endLocalDate
        self.value = value
    }
}

/// 6 大主练肌群在时间窗口内的累计组数。
public struct MuscleZoneSetCount: Identifiable, Sendable, Codable, Equatable {
    public let zone: AvatarMuscleZone
    public let displayName: String
    public let sets: Int
    public var id: String { zone.rawValue }

    public init(zone: AvatarMuscleZone, sets: Int) {
        self.zone = zone
        self.displayName = Self.label(for: zone)
        self.sets = sets
    }

    public static func label(for zone: AvatarMuscleZone) -> String {
        switch zone {
        case .chest: return "胸"
        case .shoulders: return "肩"
        case .back: return "背"
        case .abs: return "核心"
        case .legs: return "腿"
        case .arms: return "臂"
        }
    }
}

/// 单日体征输入（允许任意项缺测）。
public struct DailyBodyMetricInput: Sendable, Codable, Equatable {
    public let localDate: String
    public let weightKg: Double?
    public let bodyFatPercent: Double?
    public let activeEnergyKcal: Double?

    public init(
        localDate: String,
        weightKg: Double? = nil,
        bodyFatPercent: Double? = nil,
        activeEnergyKcal: Double? = nil
    ) {
        self.localDate = localDate
        self.weightKg = weightKg
        self.bodyFatPercent = bodyFatPercent
        self.activeEnergyKcal = activeEnergyKcal
    }
}

/// 已确认组记录的趋势聚合输入（含可选外部负重训练量 `kg·次`）。
public struct ConfirmedSetAnalyticsInput: Sendable, Codable, Equatable {
    public let setID: UUID
    public let revision: Int
    public let localDate: String
    public let exerciseID: String
    public let confirmedReps: Int
    public let volumeKgReps: Double?

    public init(
        setID: UUID,
        revision: Int,
        localDate: String,
        exerciseID: String,
        confirmedReps: Int,
        volumeKgReps: Double? = nil
    ) {
        self.setID = setID
        self.revision = revision
        self.localDate = localDate
        self.exerciseID = exerciseID
        self.confirmedReps = confirmedReps
        self.volumeKgReps = volumeKgReps
    }
}

/// 训练时长输入（来自 HealthKit、Apple Watch 或本机计时型记录，用于跨源去重后汇总）。
public struct WorkoutDurationAnalyticsInput: Sendable, Codable, Equatable {
    public let sourceID: UUID
    public let startedAt: Date
    public let localDate: String
    public let durationMinutes: Double
    public let isFromWatch: Bool

    public init(
        sourceID: UUID,
        startedAt: Date,
        localDate: String,
        durationMinutes: Double,
        isFromWatch: Bool = false
    ) {
        self.sourceID = sourceID
        self.startedAt = startedAt
        self.localDate = localDate
        self.durationMinutes = durationMinutes
        self.isFromWatch = isFromWatch
    }
}

/// 7 / 30 / 90 天运动与体征趋势完整聚合结果（供 v3 `SportTrends` 直接消费）。
public struct TrainingTrendsSnapshot: Sendable, Codable, Equatable {
    public let todayLocalDate: String
    public let windowDays: Int
    public let journalAvailable: Bool
    public let hasNoTraining: Bool
    public let pointsByMetric: [SportTrendMetric: [SportTrendPoint]]
    public let muscleSets: [MuscleZoneSetCount]

    public init(
        todayLocalDate: String,
        windowDays: Int,
        journalAvailable: Bool,
        hasNoTraining: Bool,
        pointsByMetric: [SportTrendMetric: [SportTrendPoint]],
        muscleSets: [MuscleZoneSetCount]
    ) {
        self.todayLocalDate = todayLocalDate
        self.windowDays = windowDays
        self.journalAvailable = journalAvailable
        self.hasNoTraining = hasNoTraining
        self.pointsByMetric = pointsByMetric
        self.muscleSets = muscleSets
    }

    public func points(for metric: SportTrendMetric) -> [SportTrendPoint] {
        pointsByMetric[metric] ?? []
    }

    /// 体征返回窗口内最近一次有效读数；训练累计指标返回窗口内有效读数之和（无记录返回 `nil`）。
    public func headlineValue(for metric: SportTrendMetric) -> Double? {
        let pts = points(for: metric)
        if metric.isBody {
            return pts.last(where: { $0.value != nil })?.value
        }
        let values = pts.compactMap(\.value)
        guard !values.isEmpty else { return nil }
        return (values.reduce(0, +) * 10.0).rounded() / 10.0
    }
}

/// 确定性 7/30/90 天运动趋势与跨源训练时长去重引擎（纯 Swift 6 零 UI 依赖）。
public enum TrainingAnalyticsEngine {
    public static let supportedWindows: Set<Int> = [7, 30, 90]

    public static func buildTrends(
        todayLocalDate: String,
        windowDays: Int,
        sets: [ConfirmedSetAnalyticsInput]?,
        durations: [WorkoutDurationAnalyticsInput],
        bodyMetrics: [DailyBodyMetricInput]
    ) throws(TrainingFailure) -> TrainingTrendsSnapshot {
        guard CalendarDayPlan.isValidLocalDateKey(todayLocalDate),
              supportedWindows.contains(windowDays) else {
            throw .invalidInput
        }

        let journalAvailable = sets != nil
        let dateKeys = Self.windowDateKeys(endingAt: todayLocalDate, count: windowDays)
        let dateSet = Set(dateKeys)

        // 1. 按 setID 取最高修订号并过滤非正值
        var latestSetsByID: [UUID: ConfirmedSetAnalyticsInput] = [:]
        for row in sets ?? [] where row.confirmedReps > 0 && dateSet.contains(row.localDate) {
            if let existing = latestSetsByID[row.setID] {
                if row.revision >= existing.revision {
                    latestSetsByID[row.setID] = row
                }
            } else {
                latestSetsByID[row.setID] = row
            }
        }

        // 2. 跨源去重训练时长（先按 sourceID 去重，再将 Watch 与 HealthKit 同场镜像训练合并一次）
        let dedupedDurations = Self.deduplicateDurations(
            durations.filter { $0.durationMinutes.isFinite && $0.durationMinutes > 0 && dateSet.contains($0.localDate) }
        )

        // 3. 整理每日原始桶
        var dailyReps: [String: Double] = [:]
        var dailyVolume: [String: Double] = [:]
        var dailyHasTraining = Set<String>()
        var dailyDuration: [String: Double] = [:]
        var dailyWeight: [String: Double] = [:]
        var dailyFat: [String: Double] = [:]
        var zoneSets: [AvatarMuscleZone: Int] = [:]

        for item in latestSetsByID.values {
            dailyReps[item.localDate, default: 0] += Double(item.confirmedReps)
            dailyHasTraining.insert(item.localDate)
            if let vol = item.volumeKgReps, vol.isFinite, vol > 0 {
                dailyVolume[item.localDate, default: 0] += vol
            }
            if let zone = FreeExerciseCatalog.primaryZone(for: item.exerciseID) {
                zoneSets[zone, default: 0] += 1
            }
        }

        for dur in dedupedDurations {
            dailyDuration[dur.localDate, default: 0] += dur.durationMinutes
            dailyHasTraining.insert(dur.localDate)
        }

        for metric in bodyMetrics where dateSet.contains(metric.localDate) {
            if let w = metric.weightKg, w.isFinite, w > 0 {
                dailyWeight[metric.localDate] = (w * 10.0).rounded() / 10.0
            }
            if let f = metric.bodyFatPercent, f.isFinite, f >= 0, f < 100 {
                dailyFat[metric.localDate] = (f * 10.0).rounded() / 10.0
            }
        }

        // 4. 分桶聚合（体重/体脂始终按日；训练累计在 <=30 天按日，90 天按 7 日累加）
        var pointsByMetric: [SportTrendMetric: [SportTrendPoint]] = [:]
        for metric in SportTrendMetric.allCases {
            let step = (metric.isBody || windowDays <= 30) ? 1 : 7
            var points: [SportTrendPoint] = []
            var lower = 0
            while lower < dateKeys.count {
                let upper = min(dateKeys.count, lower + step)
                let slice = dateKeys[lower..<upper]
                let value: Double?
                switch metric {
                case .weight:
                    value = slice.compactMap { dailyWeight[$0] }.last
                case .fat:
                    value = slice.compactMap { dailyFat[$0] }.last
                case .duration:
                    let vals = slice.compactMap { dailyDuration[$0] }
                    value = vals.isEmpty ? nil : (vals.reduce(0, +) * 10.0).rounded() / 10.0
                case .volume:
                    let vals = slice.compactMap { dailyVolume[$0] }
                    value = vals.isEmpty ? nil : (vals.reduce(0, +) * 10.0).rounded() / 10.0
                case .days:
                    let count = slice.filter { dailyHasTraining.contains($0) }.count
                    value = count == 0 ? nil : Double(count)
                case .reps:
                    let vals = slice.compactMap { dailyReps[$0] }
                    value = vals.isEmpty ? nil : vals.reduce(0, +)
                }
                points.append(SportTrendPoint(
                    id: lower / step,
                    startLocalDate: dateKeys[lower],
                    endLocalDate: dateKeys[upper - 1],
                    value: value
                ))
                lower += step
            }
            pointsByMetric[metric] = points
        }

        let sortedMuscles = zoneSets
            .map { MuscleZoneSetCount(zone: $0.key, sets: $0.value) }
            .sorted { lhs, rhs in
                if lhs.sets != rhs.sets { return lhs.sets > rhs.sets }
                return lhs.displayName < rhs.displayName
            }

        let hasNoTraining = journalAvailable && dailyHasTraining.isEmpty

        return TrainingTrendsSnapshot(
            todayLocalDate: todayLocalDate,
            windowDays: windowDays,
            journalAvailable: journalAvailable,
            hasNoTraining: hasNoTraining,
            pointsByMetric: pointsByMetric,
            muscleSets: sortedMuscles
        )
    }

    /// 跨源时长去重：先按 `sourceID` 去重；若 Watch 会话与 HealthKit 训练起止时间差 `<= 120s` 且时长差 `<= 2 分钟`，只保留一条。
    public static func deduplicateDurations(
        _ inputs: [WorkoutDurationAnalyticsInput]
    ) -> [WorkoutDurationAnalyticsInput] {
        var byID: [UUID: WorkoutDurationAnalyticsInput] = [:]
        for item in inputs {
            if let existing = byID[item.sourceID] {
                if item.durationMinutes > existing.durationMinutes {
                    byID[item.sourceID] = item
                }
            } else {
                byID[item.sourceID] = item
            }
        }

        let sorted = byID.values.sorted { lhs, rhs in
            if lhs.startedAt != rhs.startedAt { return lhs.startedAt < rhs.startedAt }
            if lhs.isFromWatch != rhs.isFromWatch { return lhs.isFromWatch }
            return lhs.sourceID.uuidString < rhs.sourceID.uuidString
        }

        var result: [WorkoutDurationAnalyticsInput] = []
        result.reserveCapacity(sorted.count)
        for candidate in sorted {
            let duplicatedAcrossSources = result.contains { kept in
                kept.isFromWatch != candidate.isFromWatch &&
                    abs(kept.startedAt.timeIntervalSince(candidate.startedAt)) <= 120.0 &&
                    abs(kept.durationMinutes - candidate.durationMinutes) <= 2.0
            }
            if !duplicatedAcrossSources {
                result.append(candidate)
            }
        }
        return result
    }

    /// 生成以 `todayLocalDate` 结尾的连续 `count` 个公历日键（升序）。
    public static func windowDateKeys(endingAt todayLocalDate: String, count: Int) -> [String] {
        guard count > 0, let endDate = parseUTCDate(todayLocalDate) else { return [] }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return (0..<count).reversed().compactMap { offset in
            guard let date = cal.date(byAdding: .day, value: -offset, to: endDate) else { return nil }
            let comps = cal.dateComponents([.year, .month, .day], from: date)
            guard let y = comps.year, let m = comps.month, let d = comps.day else { return nil }
            return String(format: "%04d-%02d-%02d", y, m, d)
        }
    }

    private static func parseUTCDate(_ key: String) -> Date? {
        let parts = key.split(separator: "-")
        guard parts.count == 3,
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]) else {
            return nil
        }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return cal.date(from: DateComponents(year: y, month: m, day: d))
    }
}
