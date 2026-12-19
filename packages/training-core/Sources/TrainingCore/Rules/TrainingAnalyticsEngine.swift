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

// MARK: - 端侧脱敏体态与薄弱肌群洞察引擎（PB-P4.2）

/// 减脂平台期脱敏评估档位（绝不包含精确体重、体脂率或医学诊断语义）。
public enum FatLossPlateauStatus: String, Codable, Sendable, Equatable {
    case insufficientData = "insufficient_data"
    case progressing = "progressing"
    case suspectedPlateau = "suspected_plateau"
    case rebounding = "rebounding"

    public var displayBadge: String {
        switch self {
        case .insufficientData: return "样本积累中"
        case .progressing: return "稳步推进"
        case .suspectedPlateau: return "疑似平台期"
        case .rebounding: return "小幅波动"
        }
    }
}

/// 脱敏热量平衡档位（端侧按近 7 日摄入均值与目标估算，绝不上传精确千卡数字）。
public enum CalorieBalanceBand: String, Codable, Sendable, Equatable {
    case unknown = "unknown"
    case deficit = "deficit"
    case nearMaintenance = "near_maintenance"
    case surplus = "surplus"

    public var displayLabel: String {
        switch self {
        case .unknown: return "热量样本不足"
        case .deficit: return "温和热量缺口"
        case .nearMaintenance: return "接近维持热量"
        case .surplus: return "略高于目标热量"
        }
    }
}

/// 端侧减脂趋势与平台期评估结果（供趋势页卡片展示与 Agent 脱敏投影）。
public struct FatLossPlateauAssessment: Sendable, Codable, Equatable {
    public let status: FatLossPlateauStatus
    public let calorieBand: CalorieBalanceBand
    public let trackedBodyDaysLast28: Int
    public let activeTrainingDaysLast14: Int
    public let headline: String
    public let actionableTips: [String]

    public init(
        status: FatLossPlateauStatus,
        calorieBand: CalorieBalanceBand,
        trackedBodyDaysLast28: Int,
        activeTrainingDaysLast14: Int,
        headline: String,
        actionableTips: [String]
    ) {
        self.status = status
        self.calorieBand = calorieBand
        self.trackedBodyDaysLast28 = trackedBodyDaysLast28
        self.activeTrainingDaysLast14 = activeTrainingDaysLast14
        self.headline = headline
        self.actionableTips = actionableTips
    }
}

/// 单部位肌群训练均衡度档位。
public enum MuscleBalanceLevel: String, Codable, Sendable, Equatable {
    case undertrained
    case balanced
    case dominant
}

public struct MuscleBalanceEntry: Identifiable, Sendable, Codable, Equatable {
    public let zone: AvatarMuscleZone
    public let displayName: String
    public let sets: Int
    public let level: MuscleBalanceLevel
    public var id: String { zone.rawValue }

    public init(zone: AvatarMuscleZone, sets: Int, level: MuscleBalanceLevel) {
        self.zone = zone
        self.displayName = MuscleZoneSetCount.label(for: zone)
        self.sets = sets
        self.level = level
    }
}

public struct MuscleBalanceAssessment: Sendable, Codable, Equatable {
    public let totalSets: Int
    public let entries: [MuscleBalanceEntry]
    public let undertrainedZones: [AvatarMuscleZone]
    public let dominantZones: [AvatarMuscleZone]

    public init(
        totalSets: Int,
        entries: [MuscleBalanceEntry],
        undertrainedZones: [AvatarMuscleZone],
        dominantZones: [AvatarMuscleZone]
    ) {
        self.totalSets = totalSets
        self.entries = entries
        self.undertrainedZones = undertrainedZones
        self.dominantZones = dominantZones
    }
}

/// 纯确定性端侧体态平台期与薄弱肌群识别引擎（零网络依赖、缺测不填零、绝不作医疗诊断）。
public enum TrainingInsightEngine {
    /// 评估近 28 天减脂趋势与平台期信号。
    public static func evaluatePlateau(
        todayLocalDate: String,
        bodyMetrics: [DailyBodyMetricInput],
        activeTrainingDaysLast14: Int,
        recentDailyIntakeKcal: [Double],
        dailyCalorieGoal: Int?
    ) -> FatLossPlateauAssessment {
        let calorieBand = evaluateCalorieBand(
            recentDailyIntakeKcal: recentDailyIntakeKcal,
            dailyCalorieGoal: dailyCalorieGoal
        )
        let keys28 = TrainingAnalyticsEngine.windowDateKeys(endingAt: todayLocalDate, count: 28)
        let keySet28 = Set(keys28)
        let dateIndex = Dictionary(uniqueKeysWithValues: keys28.enumerated().map { ($1, $0) })

        var weightSamples: [(index: Int, value: Double)] = []
        var fatSamples: [(index: Int, value: Double)] = []
        var trackedDays = Set<String>()

        for row in bodyMetrics where keySet28.contains(row.localDate) {
            guard let idx = dateIndex[row.localDate] else { continue }
            if let w = row.weightKg, w.isFinite, w > 10.0 {
                weightSamples.append((idx, w))
                trackedDays.insert(row.localDate)
            }
            if let bf = row.bodyFatPercent, bf.isFinite, bf >= 1.0, bf < 80.0 {
                fatSamples.append((idx, bf))
                trackedDays.insert(row.localDate)
            }
        }
        weightSamples.sort { $0.index < $1.index }
        fatSamples.sort { $0.index < $1.index }

        let activeDays = max(0, activeTrainingDaysLast14)
        guard trackedDays.count >= 4,
              let span = maxSpanDays(weightSamples: weightSamples, fatSamples: fatSamples),
              span >= 10 else {
            return FatLossPlateauAssessment(
                status: .insufficientData,
                calorieBand: calorieBand,
                trackedBodyDaysLast28: trackedDays.count,
                activeTrainingDaysLast14: activeDays,
                headline: "体征样本仍在积累中，建议连续记录 2 周以上晨重或体脂再判断趋势。",
                actionableTips: [
                    "尽量固定早晨空腹记录体重，减少水分波动干扰。",
                    "同步记录每日正餐热量与蛋白质，方便定位热量缺口。"
                ]
            )
        }

        let weightChangeRatio = relativeHalfDelta(samples: weightSamples)
        let fatPointDelta = absoluteHalfDelta(samples: fatSamples)

        let isWeightDropping = (weightChangeRatio ?? 0) <= -0.003
        let isFatDropping = (fatPointDelta ?? 0) <= -0.3
        let isWeightRising = (weightChangeRatio ?? 0) >= 0.003
        let isFatRising = (fatPointDelta ?? 0) >= 0.3

        if isWeightDropping || isFatDropping {
            return FatLossPlateauAssessment(
                status: .progressing,
                calorieBand: calorieBand,
                trackedBodyDaysLast28: trackedDays.count,
                activeTrainingDaysLast14: activeDays,
                headline: "近两周体态趋势稳步推进，当前节奏有效，无需激进压低热量。",
                actionableTips: [
                    "保持现有蛋白质摄入与力量训练频率，优先保住瘦体重。",
                    "每周关注 7 日均值趋势，忽略单日水分波动。"
                ]
            )
        }

        if isWeightRising || isFatRising {
            return FatLossPlateauAssessment(
                status: .rebounding,
                calorieBand: calorieBand,
                trackedBodyDaysLast28: trackedDays.count,
                activeTrainingDaysLast14: activeDays,
                headline: "近期体征均值有轻微回升，可能与饮食隐形热量、外食高盐或恢复波动有关。",
                actionableTips: [
                    "核对零食、饮品与烹饪用油等隐形热量来源。",
                    "保证每日步数与睡眠时长，再观察一周均值变化。"
                ]
            )
        }

        // 变化幅度落在 (-0.3%, +0.3%) 区间且保持规律训练 -> 疑似平台期
        if activeDays >= 3 {
            var tips = [
                "检查酱料、坚果与加餐等隐形热量，确认日均蛋白质充足。",
                "在不盲目砍大卡的前提下，每天增加 1500–2500 步日常非运动消耗（NEAT）。",
                "对连续重复的训练动作微调组次或替换刺激角度，必要时安排 1–2 天温和减量恢复。"
            ]
            if calorieBand == .surplus || calorieBand == .nearMaintenance {
                tips[0] = "近期摄入接近或略高于目标，建议先精准核对主食与烹调用油份量，微调 150–250 大卡缺口。"
            }
            return FatLossPlateauAssessment(
                status: .suspectedPlateau,
                calorieBand: calorieBand,
                trackedBodyDaysLast28: trackedDays.count,
                activeTrainingDaysLast14: activeDays,
                headline: "近两周在保持规律训练的情况下体征曲线趋平，疑似进入减脂平台期。",
                actionableTips: tips
            )
        }

        return FatLossPlateauAssessment(
            status: .rebounding,
            calorieBand: calorieBand,
            trackedBodyDaysLast28: trackedDays.count,
            activeTrainingDaysLast14: activeDays,
            headline: "近期体征变化较平缓且有效训练频次偏低，建议先稳住每周训练节奏。",
            actionableTips: [
                "先恢复每周 3 次以上规律力量或有氧安排。",
                "搭配高蛋白均衡三餐，再观察两周趋势。"
            ]
        )
    }

    /// 基于窗口内 6 大肌群累计组数识别薄弱（欠练）与高频肌群，自动尊重用户主动避开部位。
    public static func evaluateMuscleBalance(
        zoneSets: [AvatarMuscleZone: Int],
        avoidZones: Set<AvatarMuscleZone> = []
    ) -> MuscleBalanceAssessment {
        let total = AvatarMuscleZone.allCases.reduce(0) { $0 + max(0, zoneSets[$1] ?? 0) }
        guard total >= 6 else {
            let entries = AvatarMuscleZone.allCases.map {
                MuscleBalanceEntry(zone: $0, sets: max(0, zoneSets[$0] ?? 0), level: .balanced)
            }
            return MuscleBalanceAssessment(
                totalSets: total,
                entries: entries,
                undertrainedZones: [],
                dominantZones: []
            )
        }

        let eligibleZones = AvatarMuscleZone.allCases.filter { !avoidZones.contains($0) }
        let eligibleTotal = eligibleZones.reduce(0) { $0 + max(0, zoneSets[$1] ?? 0) }
        let average = eligibleZones.isEmpty ? 0.0 : Double(eligibleTotal) / Double(eligibleZones.count)

        var entries: [MuscleBalanceEntry] = []
        var undertrained: [AvatarMuscleZone] = []
        var dominant: [AvatarMuscleZone] = []

        for zone in AvatarMuscleZone.allCases {
            let count = max(0, zoneSets[zone] ?? 0)
            let level: MuscleBalanceLevel
            if avoidZones.contains(zone) {
                level = .balanced
            } else if average >= 1.0 && (count == 0 || Double(count) < average * 0.5) {
                level = .undertrained
                undertrained.append(zone)
            } else if average >= 1.0 && count >= 4 && Double(count) >= average * 1.4 {
                level = .dominant
                dominant.append(zone)
            } else {
                level = .balanced
            }
            entries.append(MuscleBalanceEntry(zone: zone, sets: count, level: level))
        }

        undertrained.sort { (zoneSets[$0] ?? 0) < (zoneSets[$1] ?? 0) }
        dominant.sort { (zoneSets[$0] ?? 0) > (zoneSets[$1] ?? 0) }
        return MuscleBalanceAssessment(
            totalSets: total,
            entries: entries,
            undertrainedZones: undertrained,
            dominantZones: dominant
        )
    }

    private static func evaluateCalorieBand(
        recentDailyIntakeKcal: [Double],
        dailyCalorieGoal: Int?
    ) -> CalorieBalanceBand {
        let valid = recentDailyIntakeKcal.filter { $0.isFinite && $0 > 0 }
        guard valid.count >= 2, let goal = dailyCalorieGoal, goal > 0 else {
            return .unknown
        }
        let avg = valid.reduce(0, +) / Double(valid.count)
        let ratio = avg / Double(goal)
        if ratio <= 0.92 { return .deficit }
        if ratio <= 1.05 { return .nearMaintenance }
        return .surplus
    }

    private static func maxSpanDays(
        weightSamples: [(index: Int, value: Double)],
        fatSamples: [(index: Int, value: Double)]
    ) -> Int? {
        var best: Int?
        if let first = weightSamples.first, let last = weightSamples.last {
            best = max(best ?? 0, last.index - first.index)
        }
        if let first = fatSamples.first, let last = fatSamples.last {
            best = max(best ?? 0, last.index - first.index)
        }
        return best
    }

    private static func relativeHalfDelta(samples: [(index: Int, value: Double)]) -> Double? {
        guard samples.count >= 4 else { return nil }
        let mid = samples.count / 2
        let early = samples[..<mid].map(\.value)
        let recent = samples[mid...].map(\.value)
        let earlyAvg = early.reduce(0, +) / Double(early.count)
        let recentAvg = recent.reduce(0, +) / Double(recent.count)
        guard earlyAvg > 0 else { return nil }
        return (recentAvg - earlyAvg) / earlyAvg
    }

    private static func absoluteHalfDelta(samples: [(index: Int, value: Double)]) -> Double? {
        guard samples.count >= 4 else { return nil }
        let mid = samples.count / 2
        let early = samples[..<mid].map(\.value)
        let recent = samples[mid...].map(\.value)
        let earlyAvg = early.reduce(0, +) / Double(early.count)
        let recentAvg = recent.reduce(0, +) / Double(recent.count)
        return recentAvg - earlyAvg
    }
}
