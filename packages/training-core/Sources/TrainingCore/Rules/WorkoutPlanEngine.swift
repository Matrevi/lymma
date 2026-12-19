import Foundation

/// 建档健身目标。
public enum FitnessGoal: String, CaseIterable, Codable, Sendable, Equatable {
    case muscleGain = "muscle_gain"
    case fatLoss = "fat_loss"
    case toning = "toning"
    case maintain = "maintain"
}

/// 训练基础水平。
public enum TrainingExperience: String, CaseIterable, Codable, Sendable, Equatable {
    case beginner
    case intermediate
}

/// 常用器械环境。
public enum EquipmentEnvironment: String, CaseIterable, Codable, Sendable, Equatable {
    case dumbbellHome = "dumbbell_home"
    case commercialGym = "commercial_gym"
    case bodyweight = "bodyweight"
}

/// 首次建档训练与营养偏好画像（全部字段可跳过且带合理默认值）。
public struct TrainingProfile: Sendable, Codable, Equatable {
    public let goal: FitnessGoal
    public let daysPerWeek: Int
    public let experience: TrainingExperience
    public let equipmentEnvironment: EquipmentEnvironment
    public let avoidZones: Set<AvatarMuscleZone>
    public let heightCm: Double?
    public let weightKg: Double?
    public let ageYears: Int?
    public let dailyProteinTargetGrams: Double?
    public let dailyEnergyTargetKcal: Double?
    public let selectedAvatarID: String

    public init(
        goal: FitnessGoal = .toning,
        daysPerWeek: Int? = nil,
        experience: TrainingExperience = .beginner,
        equipmentEnvironment: EquipmentEnvironment = .dumbbellHome,
        avoidZones: Set<AvatarMuscleZone> = [],
        heightCm: Double? = nil,
        weightKg: Double? = nil,
        ageYears: Int? = nil,
        dailyProteinTargetGrams: Double? = nil,
        dailyEnergyTargetKcal: Double? = nil,
        selectedAvatarID: String = AvatarProfileCatalog.defaultMascotID
    ) {
        let defaultDays = experience == .beginner ? 3 : 4
        let clampedDays = min(6, max(2, daysPerWeek ?? defaultDays))
        self.goal = goal
        self.daysPerWeek = clampedDays
        self.experience = experience
        self.equipmentEnvironment = equipmentEnvironment
        self.avoidZones = avoidZones
        self.heightCm = heightCm
        self.weightKg = weightKg
        self.ageYears = ageYears
        self.dailyProteinTargetGrams = dailyProteinTargetGrams
        self.dailyEnergyTargetKcal = dailyEnergyTargetKcal
        self.selectedAvatarID = AvatarProfileCatalog.isValidAvatarID(selectedAvatarID)
            ? selectedAvatarID
            : AvatarProfileCatalog.defaultMascotID
    }
}

/// 周一至周日枚举（1 = 周一 ... 7 = 周日）。
public enum PlanWeekday: Int, CaseIterable, Codable, Sendable, Equatable, Hashable, Comparable {
    case monday = 1, tuesday, wednesday, thursday, friday, saturday, sunday

    public static func < (lhs: PlanWeekday, rhs: PlanWeekday) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// 周计划或购物车内的单条动作目标（修改计划目标绝不回写已完成的历史组）。
public struct PlanExerciseItem: Identifiable, Sendable, Codable, Equatable {
    public let id: UUID
    public let exerciseID: String
    public var targetSets: Int
    public var targetRepsMin: Int
    public var targetRepsMax: Int
    public var targetLoadValue: Double?
    public var targetLoadUnit: WeightUnit
    public var targetLoadScope: LoadScope
    public var restSeconds: Int

    public init(
        id: UUID = UUID(),
        exerciseID: String,
        targetSets: Int = 3,
        targetRepsMin: Int = 8,
        targetRepsMax: Int = 12,
        targetLoadValue: Double? = nil,
        targetLoadUnit: WeightUnit = .kg,
        targetLoadScope: LoadScope = .perHandBothArms,
        restSeconds: Int = 60
    ) {
        self.id = id
        self.exerciseID = exerciseID
        self.targetSets = targetSets
        self.targetRepsMin = targetRepsMin
        self.targetRepsMax = targetRepsMax
        self.targetLoadValue = targetLoadValue
        self.targetLoadUnit = targetLoadUnit
        self.targetLoadScope = targetLoadScope
        self.restSeconds = restSeconds
    }
}

public enum DayPlanStatus: String, Codable, Sendable, Equatable {
    case pending
    case inProgress
    case completed
    case rescheduled
    case skipped
    case restDay
}

public struct DayPlan: Sendable, Codable, Equatable {
    public let weekday: PlanWeekday
    public var title: String
    public var status: DayPlanStatus
    public var items: [PlanExerciseItem]

    public var isRestDay: Bool { status == .restDay }

    public init(weekday: PlanWeekday, title: String, status: DayPlanStatus, items: [PlanExerciseItem]) {
        self.weekday = weekday
        self.title = title
        self.status = status
        self.items = items
    }
}

public struct WeeklyPlan: Sendable, Codable, Equatable {
    public let planID: UUID
    public let ruleVersion: Int
    public var revision: Int
    public var days: [DayPlan]

    public init(planID: UUID = UUID(), ruleVersion: Int = 1, revision: Int = 1, days: [DayPlan]) {
        self.planID = planID
        self.ruleVersion = ruleVersion
        self.revision = revision
        self.days = days
    }
}

public struct WorkoutCart: Sendable, Codable, Equatable {
    public var revision: Int
    public var targetWeekday: PlanWeekday?
    public var items: [PlanExerciseItem]

    public init(revision: Int = 1, targetWeekday: PlanWeekday? = nil, items: [PlanExerciseItem] = []) {
        self.revision = revision
        self.targetWeekday = targetWeekday
        self.items = items
    }
}

public struct WorkoutCartSummary: Sendable, Equatable {
    public let exerciseCount: Int
    public let totalSets: Int
    public let estimatedMinutes: Int
    public let coveredZones: [AvatarMuscleZone]

    public init(exerciseCount: Int, totalSets: Int, estimatedMinutes: Int, coveredZones: [AvatarMuscleZone]) {
        self.exerciseCount = exerciseCount
        self.totalSets = totalSets
        self.estimatedMinutes = estimatedMinutes
        self.coveredZones = coveredZones
    }
}

/// 统一结构化计划改动操作（同时供本机 Tier-1 顾问与未来云端 Personal Agent 共用）。
public enum PlanOperation: Sendable, Codable, Equatable {
    case add(weekday: PlanWeekday?, item: PlanExerciseItem)
    case remove(weekday: PlanWeekday?, exerciseID: String)
    case reorder(weekday: PlanWeekday?, orderedExerciseIDs: [String])
    case updateTarget(
        weekday: PlanWeekday?,
        exerciseID: String,
        targetSets: Int?,
        targetRepsMin: Int?,
        targetRepsMax: Int?,
        targetLoadValue: Double?
    )
    case setRestDay(weekday: PlanWeekday, isRestDay: Bool)
}

public enum PlanAdvisorIssueKind: String, Codable, Sendable, Equatable {
    case pushPullImbalance = "push_pull_imbalance"
    case dailyVolumeWarning = "daily_volume_warning"
    case compoundOrderOptimization = "compound_order_optimization"
    case recentMuscleLoadConflict = "recent_muscle_load_conflict"
    case equipmentReplacement = "equipment_replacement"
    case doubleProgression = "double_progression"
    case elasticReschedule = "elastic_reschedule"
    case deloadProtection = "deload_protection"
}

/// 草案预览建议卡（必须经用户确认后才应用至 `WorkoutCart` 或 `WeeklyPlan`）。
public struct PlanAdjustmentSuggestion: Identifiable, Sendable, Codable, Equatable {
    public let id: UUID
    public let kind: PlanAdvisorIssueKind
    public let title: String
    public let rationale: String
    public let actionLabel: String
    public let operations: [PlanOperation]

    public init(
        id: UUID = UUID(),
        kind: PlanAdvisorIssueKind,
        title: String,
        rationale: String,
        actionLabel: String,
        operations: [PlanOperation]
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.rationale = rationale
        self.actionLabel = actionLabel
        self.operations = operations
    }
}

/// 周计划生成、计划车汇总、强校验门禁与结构化操作应用。
public enum WorkoutPlanEngine {
    public static let maxSafeSetsPerExercise = 10
    public static let maxSafeReps = 100

    /// 离线确定性秒级生成周分化计划（2–3 天全身 / 4 天上下肢 / 5–6 天推拉腿，穿插计划休息日）。
    public static func generateWeeklyPlan(profile: TrainingProfile) -> WeeklyPlan {
        let repRange: (Int, Int)
        let setsPerExercise: Int
        let restSec: Int
        switch profile.goal {
        case .muscleGain:
            repRange = (8, 12)
            setsPerExercise = profile.experience == .beginner ? 3 : 4
            restSec = 75
        case .fatLoss:
            repRange = (12, 15)
            setsPerExercise = 3
            restSec = 45
        case .toning, .maintain:
            repRange = (10, 12)
            setsPerExercise = 3
            restSec = 60
        }

        func makeItems(_ ids: [String]) -> [PlanExerciseItem] {
            ids.compactMap { id in
                guard let def = ExerciseCatalog.definition(for: id),
                      !profile.avoidZones.contains(def.primaryZone) else {
                    return nil
                }
                return PlanExerciseItem(
                    exerciseID: id,
                    targetSets: setsPerExercise,
                    targetRepsMin: repRange.0,
                    targetRepsMax: repRange.1,
                    restSeconds: restSec
                )
            }
        }

        let isBodyweightOnly = profile.equipmentEnvironment == .bodyweight
        let fullBodyA = isBodyweightOnly
            ? ["bodyweight-squat", "plank", "jumping_jack", "burpee"]
            : ["dumbbell_squat", "dumbbell_bench_press", "single_arm_dumbbell_row", "plank"]
        let fullBodyB = isBodyweightOnly
            ? ["bodyweight-squat", "burpee", "plank", "jumping_jack"]
            : ["dumbbell_romanian_deadlift", "dumbbell_lateral_raise", "dumbbell_bicep_curl", "dumbbell_overhead_tricep_extension"]
        let upperDay = isBodyweightOnly
            ? ["plank", "burpee", "jumping_jack"]
            : ["dumbbell_bench_press", "single_arm_dumbbell_row", "dumbbell_lateral_raise", "dumbbell_bicep_curl"]
        let lowerDay = isBodyweightOnly
            ? ["bodyweight-squat", "jumping_jack", "plank"]
            : ["dumbbell_squat", "dumbbell_romanian_deadlift", "plank"]
        let pushDay = isBodyweightOnly
            ? ["burpee", "plank", "jumping_jack"]
            : ["dumbbell_bench_press", "dumbbell_shoulder_press", "dumbbell_lateral_raise", "dumbbell_overhead_tricep_extension"]
        let pullDay = isBodyweightOnly
            ? ["plank", "jumping_jack", "bodyweight-squat"]
            : ["single_arm_dumbbell_row", "dumbbell_bicep_curl", "plank"]

        let trainingSchedule: [(PlanWeekday, String, [String])]
        switch profile.daysPerWeek {
        case 2:
            trainingSchedule = [
                (.monday, "全身力量 A", fullBodyA),
                (.thursday, "全身力量 B", fullBodyB)
            ]
        case 3:
            trainingSchedule = [
                (.monday, "全身力量 A", fullBodyA),
                (.wednesday, "全身力量 B", fullBodyB),
                (.friday, "全身综合", fullBodyA)
            ]
        case 4:
            trainingSchedule = [
                (.monday, "上肢训练 A", upperDay),
                (.tuesday, "下肢与核心 A", lowerDay),
                (.thursday, "上肢训练 B", upperDay),
                (.friday, "下肢与核心 B", lowerDay)
            ]
        case 5:
            trainingSchedule = [
                (.monday, "推类训练（胸肩三头）", pushDay),
                (.tuesday, "拉类训练（背二头）", pullDay),
                (.wednesday, "下肢与核心", lowerDay),
                (.friday, "上肢均衡", upperDay),
                (.saturday, "下肢巩固", lowerDay)
            ]
        default: // 6
            trainingSchedule = [
                (.monday, "推类训练 A", pushDay),
                (.tuesday, "拉类训练 A", pullDay),
                (.wednesday, "下肢与核心 A", lowerDay),
                (.thursday, "推类训练 B", pushDay),
                (.friday, "拉类训练 B", pullDay),
                (.saturday, "下肢与核心 B", lowerDay)
            ]
        }

        let byDay = Dictionary(uniqueKeysWithValues: trainingSchedule.map { ($0.0, ($0.1, $0.2)) })
        let days = PlanWeekday.allCases.map { weekday -> DayPlan in
            if let (title, ids) = byDay[weekday] {
                let items = makeItems(ids)
                if items.isEmpty {
                    return DayPlan(weekday: weekday, title: "主动恢复日", status: .restDay, items: [])
                }
                return DayPlan(weekday: weekday, title: title, status: .pending, items: items)
            }
            return DayPlan(weekday: weekday, title: "计划休息日", status: .restDay, items: [])
        }
        return WeeklyPlan(days: days)
    }

    /// 汇总购物车/单日清单的动作数、总组数、覆盖肌群与预估耗时（分钟）。
    public static func summarize(_ items: [PlanExerciseItem]) -> WorkoutCartSummary {
        var totalSets = 0
        var totalSeconds = 0
        var zones: [AvatarMuscleZone] = []
        var seenZones = Set<AvatarMuscleZone>()

        for item in items {
            let sets = max(0, item.targetSets)
            totalSets += sets
            // 每组约 45 秒执行时间 + 组间休息
            totalSeconds += sets * (45 + max(0, item.restSeconds))
            if let zone = FreeExerciseCatalog.primaryZone(for: item.exerciseID),
               seenZones.insert(zone).inserted {
                zones.append(zone)
            }
        }
        let minutes = items.isEmpty ? 0 : max(5, Int(ceil(Double(totalSeconds) / 60.0)))
        return WorkoutCartSummary(
            exerciseCount: items.count,
            totalSets: totalSets,
            estimatedMinutes: minutes,
            coveredZones: zones
        )
    }

    /// 强校验门禁：拦截不存在于本地动作库（精编 18 项 + 887 全量库）的幻觉动作或非法超量参数。
    public static func validate(_ operations: [PlanOperation]) throws(TrainingFailure) {
        for op in operations {
            switch op {
            case .add(_, let item):
                guard FreeExerciseCatalog.supportsForJournal(item.exerciseID),
                      (1...maxSafeSetsPerExercise).contains(item.targetSets),
                      (1...maxSafeReps).contains(item.targetRepsMin),
                      item.targetRepsMin <= item.targetRepsMax,
                      item.targetRepsMax <= maxSafeReps,
                      item.restSeconds >= 0 else {
                    throw .invalidInput
                }
                if let load = item.targetLoadValue, (!load.isFinite || load <= 0) {
                    throw .invalidInput
                }
            case .remove(_, let exerciseID):
                guard FreeExerciseCatalog.supportsForJournal(exerciseID) else { throw .invalidInput }
            case .reorder(_, let orderedIDs):
                guard !orderedIDs.isEmpty,
                      orderedIDs.allSatisfy({ FreeExerciseCatalog.supportsForJournal($0) }) else {
                    throw .invalidInput
                }
            case .updateTarget(_, let exerciseID, let sets, let minR, let maxR, let load):
                guard FreeExerciseCatalog.supportsForJournal(exerciseID) else { throw .invalidInput }
                if let sets, !(1...maxSafeSetsPerExercise).contains(sets) { throw .invalidInput }
                if let minR, !(1...maxSafeReps).contains(minR) { throw .invalidInput }
                if let maxR, !(1...maxSafeReps).contains(maxR) { throw .invalidInput }
                if let minR, let maxR, minR > maxR { throw .invalidInput }
                if let load, (!load.isFinite || load <= 0) { throw .invalidInput }
            case .setRestDay:
                break
            }
        }
    }

    /// 将经用户确认的结构化操作应用到购物车副本（先跑强校验门禁）。
    public static func apply(_ operations: [PlanOperation], to cart: WorkoutCart) throws(TrainingFailure) -> WorkoutCart {
        try validate(operations)
        var updated = cart
        updated.items = applyToItems(operations, items: updated.items)
        updated.revision += 1
        return updated
    }

    /// 将经用户确认的结构化操作应用到周计划副本（先跑强校验门禁，不触碰历史完成组）。
    public static func apply(_ operations: [PlanOperation], to plan: WeeklyPlan) throws(TrainingFailure) -> WeeklyPlan {
        try validate(operations)
        var updated = plan

        for op in operations {
            switch op {
            case .setRestDay(let weekday, let isRestDay):
                if let idx = updated.days.firstIndex(where: { $0.weekday == weekday }) {
                    if isRestDay {
                        updated.days[idx].status = .restDay
                        updated.days[idx].title = "计划休息日"
                        updated.days[idx].items = []
                    } else if updated.days[idx].status == .restDay {
                        updated.days[idx].status = .pending
                        updated.days[idx].title = "自定义训练日"
                    }
                }
            case .add(let weekday, _), .remove(let weekday, _), .reorder(let weekday, _), .updateTarget(let weekday, _, _, _, _, _):
                let targetDay = weekday ?? .monday
                if let idx = updated.days.firstIndex(where: { $0.weekday == targetDay }) {
                    updated.days[idx].items = applyToItems([op], items: updated.days[idx].items)
                    if !updated.days[idx].items.isEmpty && updated.days[idx].status == .restDay {
                        updated.days[idx].status = .pending
                    }
                }
            }
        }
        updated.revision += 1
        return updated
    }

    private static func applyToItems(_ operations: [PlanOperation], items: [PlanExerciseItem]) -> [PlanExerciseItem] {
        var result = items
        for op in operations {
            switch op {
            case .add(_, let item):
                result.append(item)
            case .remove(_, let exerciseID):
                result.removeAll { $0.exerciseID == exerciseID }
            case .reorder(_, let orderedIDs):
                let rank = Dictionary(uniqueKeysWithValues: orderedIDs.enumerated().map { ($1, $0) })
                result.sort { lhs, rhs in
                    (rank[lhs.exerciseID] ?? Int.max) < (rank[rhs.exerciseID] ?? Int.max)
                }
            case .updateTarget(_, let exerciseID, let sets, let minR, let maxR, let load):
                for idx in result.indices where result[idx].exerciseID == exerciseID {
                    if let sets { result[idx].targetSets = sets }
                    if let minR { result[idx].targetRepsMin = minR }
                    if let maxR { result[idx].targetRepsMax = maxR }
                    if let load { result[idx].targetLoadValue = load }
                }
            case .setRestDay:
                break
            }
        }
        return result
    }
}

/// Tier-1 本机确定性旁侧顾问体检引擎（100% 离线，< 50 ms，覆盖规格全部 5 项体检）。
public enum PlanAdvisorEngine {
    private static let pushExerciseIDs: Set<String> = [
        "dumbbell_bench_press", "dumbbell_shoulder_press", "dumbbell_lateral_raise", "dumbbell_overhead_tricep_extension"
    ]
    private static let pullExerciseIDs: Set<String> = [
        "single_arm_dumbbell_row"
    ]
    private static let compoundExerciseIDs: Set<String> = [
        "bodyweight-squat", "dumbbell_squat", "dumbbell_romanian_deadlift",
        "dumbbell_bench_press", "single_arm_dumbbell_row", "dumbbell_shoulder_press", "burpee"
    ]
    private static let isolationExerciseIDs: Set<String> = [
        "dumbbell_bicep_curl", "dumbbell_lateral_raise", "dumbbell_overhead_tricep_extension", "plank"
    ]

    public static func inspect(
        items: [PlanExerciseItem],
        weekday: PlanWeekday? = nil,
        profile: TrainingProfile = TrainingProfile(),
        highLoadZones48h: Set<AvatarMuscleZone> = [],
        unavailableEquipment: Set<EquipmentKind> = []
    ) -> [PlanAdjustmentSuggestion] {
        guard !items.isEmpty else { return [] }
        var suggestions: [PlanAdjustmentSuggestion] = []

        // 1. 推拉与肌群均衡检查（>= 3 个推类且缺拉类）
        let pushCount = items.filter { pushExerciseIDs.contains($0.exerciseID) }.count
        let pullCount = items.filter { pullExerciseIDs.contains($0.exerciseID) }.count
        if pushCount >= 3 && pullCount == 0 {
            let rowItem = PlanExerciseItem(exerciseID: "single_arm_dumbbell_row", targetSets: 3, targetRepsMin: 8, targetRepsMax: 12)
            suggestions.append(PlanAdjustmentSuggestion(
                kind: .pushPullImbalance,
                title: "推类动作偏多，建议平衡背部拉类",
                rationale: "当前已选 \(pushCount) 个推类动作且缺少背部拉类，加入单臂哑铃划船可平衡前后肌群负荷。",
                actionLabel: "+ 一键加单臂划船",
                operations: [.add(weekday: weekday, item: rowItem)]
            ))
        }

        // 2. 单日容量与时长预警（新手 > 16 组 / 进阶 > 20 组 或 预估 > 70 分钟）
        let summary = WorkoutPlanEngine.summarize(items)
        let setLimit = profile.experience == .beginner ? 16 : 20
        if summary.totalSets > setLimit || summary.estimatedMinutes > 70 {
            let trimOps: [PlanOperation] = items.compactMap { item in
                guard item.targetSets > 2 else { return nil }
                return .updateTarget(
                    weekday: weekday,
                    exerciseID: item.exerciseID,
                    targetSets: item.targetSets - 1,
                    targetRepsMin: nil,
                    targetRepsMax: nil,
                    targetLoadValue: nil
                )
            }
            suggestions.append(PlanAdjustmentSuggestion(
                kind: .dailyVolumeWarning,
                title: "单日训练量偏高，后程易出现代偿",
                rationale: "当前共 \(summary.totalSets) 组、约 \(summary.estimatedMinutes) 分钟（建议上限 \(setLimit) 组 / 70 分钟），可各精简 1 组保持质量。",
                actionLabel: "一键精简组数",
                operations: trimOps
            ))
        }

        // 3. 动作顺序优化（小肌群孤立排在多关节复合动作前）
        if let firstIsolation = items.firstIndex(where: { isolationExerciseIDs.contains($0.exerciseID) }),
           let lastCompound = items.lastIndex(where: { compoundExerciseIDs.contains($0.exerciseID) }),
           firstIsolation < lastCompound {
            let sortedIDs = items.sorted { lhs, rhs in
                let lComp = compoundExerciseIDs.contains(lhs.exerciseID) ? 0 : 1
                let rComp = compoundExerciseIDs.contains(rhs.exerciseID) ? 0 : 1
                return lComp < rComp
            }.map(\.exerciseID)
            suggestions.append(PlanAdjustmentSuggestion(
                kind: .compoundOrderOptimization,
                title: "建议将复合动作排在孤立动作之前",
                rationale: "先完成多关节复合动作（如卧推、深蹲、划船）再练手臂或侧平举，能更好保持动作稳定。",
                actionLabel: "一键智能排序",
                operations: [.reorder(weekday: weekday, orderedExerciseIDs: sortedIDs)]
            ))
        }

        // 4. 近 48 小时高负荷珊瑚肌群冲突提醒
        if !highLoadZones48h.isEmpty {
            let conflicting = items.filter { item in
                guard let zone = ExerciseCatalog.definition(for: item.exerciseID)?.primaryZone else { return false }
                return highLoadZones48h.contains(zone)
            }
            if !conflicting.isEmpty {
                let reduceOps: [PlanOperation] = conflicting.compactMap { item in
                    let reduced = max(1, item.targetSets - 1)
                    guard reduced != item.targetSets else { return nil }
                    return .updateTarget(
                        weekday: weekday,
                        exerciseID: item.exerciseID,
                        targetSets: reduced,
                        targetRepsMin: nil,
                        targetRepsMax: nil,
                        targetLoadValue: nil
                    )
                }
                suggestions.append(PlanAdjustmentSuggestion(
                    kind: .recentMuscleLoadConflict,
                    title: "部分肌群近 48 小时负荷较高",
                    rationale: "检测到 \(conflicting.count) 个动作与近 48h 较高负荷部位重叠，建议先减 1 组或换练其他部位。",
                    actionLabel: "重叠动作各减 1 组",
                    operations: reduceOps
                ))
            }
        }

        // 5. 器械等价替换建议
        if !unavailableEquipment.isEmpty {
            for item in items {
                guard let def = ExerciseCatalog.definition(for: item.exerciseID),
                      unavailableEquipment.contains(def.equipment) else {
                    continue
                }
                if let replacement = ExerciseCatalog.all.first(where: {
                    $0.id != def.id && $0.primaryZone == def.primaryZone && !unavailableEquipment.contains($0.equipment)
                }) {
                    let swapped = PlanExerciseItem(
                        exerciseID: replacement.id,
                        targetSets: item.targetSets,
                        targetRepsMin: item.targetRepsMin,
                        targetRepsMax: item.targetRepsMax,
                        restSeconds: item.restSeconds
                    )
                    suggestions.append(PlanAdjustmentSuggestion(
                        kind: .equipmentReplacement,
                        title: "\(def.displayName) 可替换为 \(replacement.displayName)",
                        rationale: "当前器械暂不可用，已按同肌群匹配离线可用替代动作。",
                        actionLabel: "一键替换动作",
                        operations: [
                            .remove(weekday: weekday, exerciseID: def.id),
                            .add(weekday: weekday, item: swapped)
                        ]
                    ))
                }
            }
        }

        return suggestions
    }
}

/// 单个动作近期训练表现摘要（用于自适应进阶/减量评估）。
public struct ExercisePerformanceSummary: Sendable, Codable, Equatable {
    public let exerciseID: String
    public let weekday: PlanWeekday?
    public let consecutiveTargetMetSessions: Int
    public let recentCompletionRate: Double
    public let cleanRepRatio: Double?
    public let velocityLossPercent: Double?
    public let userReportedDiscomfort: Bool
    public let currentTargetSets: Int
    public let currentTargetRepsMax: Int
    public let currentLoadKg: Double?

    public init(
        exerciseID: String,
        weekday: PlanWeekday? = nil,
        consecutiveTargetMetSessions: Int,
        recentCompletionRate: Double,
        cleanRepRatio: Double? = nil,
        velocityLossPercent: Double? = nil,
        userReportedDiscomfort: Bool = false,
        currentTargetSets: Int = 3,
        currentTargetRepsMax: Int = 12,
        currentLoadKg: Double? = nil
    ) {
        self.exerciseID = exerciseID
        self.weekday = weekday
        self.consecutiveTargetMetSessions = consecutiveTargetMetSessions
        self.recentCompletionRate = recentCompletionRate
        self.cleanRepRatio = cleanRepRatio
        self.velocityLossPercent = velocityLossPercent
        self.userReportedDiscomfort = userReportedDiscomfort
        self.currentTargetSets = currentTargetSets
        self.currentTargetRepsMax = currentTargetRepsMax
        self.currentLoadKg = currentLoadKg
    }
}

/// 基于训练量与效果的自适应调整建议生成器（所有建议须经用户确认才生效，绝不静默改写）。
public enum AdaptiveProgressionEngine {
    public static func suggestAdjustments(
        performances: [ExercisePerformanceSummary]
    ) -> [PlanAdjustmentSuggestion] {
        var suggestions: [PlanAdjustmentSuggestion] = []

        for perf in performances {
            guard let def = ExerciseCatalog.definition(for: perf.exerciseID) else { continue }

            // 优先级 1：不适 / 代偿增多 (< 60%) / 速度衰减持续 >= 25% -> 立即停进阶，建议减量或恢复日
            let highCompensation = (perf.cleanRepRatio ?? 1.0) < 0.60
            let highVelocityLoss = (perf.velocityLossPercent ?? 0.0) >= 25.0
            if perf.userReportedDiscomfort || highCompensation || highVelocityLoss {
                let deloadSets = max(1, perf.currentTargetSets - 1)
                let deloadLoad = perf.currentLoadKg.map { max(1.0, $0 - 2.0) }
                var ops: [PlanOperation] = [
                    .updateTarget(
                        weekday: perf.weekday,
                        exerciseID: perf.exerciseID,
                        targetSets: deloadSets,
                        targetRepsMin: nil,
                        targetRepsMax: nil,
                        targetLoadValue: deloadLoad
                    )
                ]
                if perf.userReportedDiscomfort, let day = perf.weekday {
                    ops = [.setRestDay(weekday: day, isRestDay: true)]
                }
                suggestions.append(PlanAdjustmentSuggestion(
                    kind: .deloadProtection,
                    title: "\(def.displayName) 建议减量或安排恢复",
                    rationale: perf.userReportedDiscomfort
                        ? "你标记了身体不适，已停止进阶并建议改为恢复日，必要时请寻求专业意见。"
                        : "近期动作稳定性或速度保持偏低，建议先减 1 组或下调一档负重稳固动作。",
                    actionLabel: perf.userReportedDiscomfort ? "切换为恢复日" : "采纳减量保护",
                    operations: ops
                ))
                continue
            }

            // 优先级 2：完成率 < 60% -> 弹性收缩组数以匹配真实可坚持时长
            if perf.recentCompletionRate < 0.60 {
                let trimmedSets = max(1, perf.currentTargetSets - 1)
                suggestions.append(PlanAdjustmentSuggestion(
                    kind: .elasticReschedule,
                    title: "\(def.displayName) 建议弹性精简组数",
                    rationale: "近期完成率偏低，先把目标调整为 \(trimmedSets) 组更容易稳定坚持。",
                    actionLabel: "调整为 \(trimmedSets) 组",
                    operations: [
                        .updateTarget(
                            weekday: perf.weekday,
                            exerciseID: perf.exerciseID,
                            targetSets: trimmedSets,
                            targetRepsMin: nil,
                            targetRepsMax: nil,
                            targetLoadValue: nil
                        )
                    ]
                ))
                continue
            }

            // 优先级 3：连续 2 次达标且无纠错率 >= 80% 且无不适 -> 温和双进阶
            if perf.consecutiveTargetMetSessions >= 2 && (perf.cleanRepRatio ?? 0.0) >= 0.80 {
                let nextLoad = perf.currentLoadKg.map { $0 + 1.5 }
                let nextRepsMax = nextLoad == nil ? min(WorkoutPlanEngine.maxSafeReps, perf.currentTargetRepsMax + 2) : nil
                suggestions.append(PlanAdjustmentSuggestion(
                    kind: .doubleProgression,
                    title: "\(def.displayName) 已稳态达标，可温和进阶",
                    rationale: "连续 2 次完成目标且可评价无纠错比例达到 80% 以上，建议下次温和微增。",
                    actionLabel: nextLoad != nil ? "负重 +1.5 kg" : "目标次数 +2 次",
                    operations: [
                        .updateTarget(
                            weekday: perf.weekday,
                            exerciseID: perf.exerciseID,
                            targetSets: nil,
                            targetRepsMin: nil,
                            targetRepsMax: nextRepsMax,
                            targetLoadValue: nextLoad
                        )
                    ]
                ))
            }
        }

        return suggestions
    }
}

// MARK: - v3 日历级排课与滚动分化训练目标（P0-3）

/// 分化部位焦点（对齐 v3 `TrainingFocus`）。
public enum TrainingFocusKind: String, CaseIterable, Codable, Sendable, Equatable, Hashable {
    case legs = "legs"
    case chestAndShoulders = "chest_and_shoulders"
    case backAndArms = "back_and_arms"
    case chest = "chest"
    case back = "back"
    case shoulders = "shoulders"
    case arms = "arms"

    public var displayTitle: String {
        switch self {
        case .legs: return "腿部"
        case .chestAndShoulders: return "胸肩"
        case .backAndArms: return "背臂"
        case .chest: return "胸部"
        case .back: return "背部"
        case .shoulders: return "肩部"
        case .arms: return "手臂"
        }
    }

    public var defaultExerciseIDs: [String] {
        switch self {
        case .legs: return ["high_knees", "standing_calf_raise"]
        case .chest: return ["dumbbell_bench_press", "push_up"]
        case .chestAndShoulders: return ["dumbbell_bench_press", "dumbbell_lateral_raise", "push_up"]
        case .backAndArms: return ["single_arm_dumbbell_row", "dumbbell_bicep_curl"]
        case .arms: return ["dumbbell_bicep_curl"]
        case .shoulders: return ["dumbbell_lateral_raise"]
        case .back: return ["single_arm_dumbbell_row"]
        }
    }
}

/// 三分化 / 五分化枚举（对齐 v3 `TrainingSplit`）。
public enum TrainingSplitKind: String, CaseIterable, Codable, Sendable, Equatable {
    case three = "three"
    case five = "five"

    public var stages: [TrainingFocusKind] {
        switch self {
        case .three: return [.legs, .chestAndShoulders, .backAndArms]
        case .five: return [.legs, .chest, .back, .shoulders, .arms]
        }
    }
}

/// 用户训练目标与分化滚动顺序（未主动保存前在 `LocalPlanStore` 返回 `nil`，对齐 v3 `hasGoals`）。
public struct TrainingGoalsRecord: Sendable, Codable, Equatable {
    public var dailyActiveKcalGoal: Int
    public var weeklyDaysGoal: Int
    public var splitCycle: [TrainingFocusKind]
    /// 可选周期起始本地日期（`YYYY-MM-DD`），用于计算滚动分化进度。
    public var cycleStartDate: String?

    public init(
        dailyActiveKcalGoal: Int = 500,
        weeklyDaysGoal: Int = 3,
        splitCycle: [TrainingFocusKind] = TrainingSplitKind.three.stages,
        cycleStartDate: String? = nil
    ) {
        self.dailyActiveKcalGoal = dailyActiveKcalGoal
        self.weeklyDaysGoal = weeklyDaysGoal
        self.splitCycle = splitCycle
        self.cycleStartDate = cycleStartDate
    }

    public var split: TrainingSplitKind {
        splitCycle.count == 5 ? .five : .three
    }

    public var isValid: Bool {
        guard (1...99_999).contains(dailyActiveKcalGoal),
              (2...6).contains(weeklyDaysGoal),
              splitCycle.count == split.stages.count,
              Set(splitCycle) == Set(split.stages) else {
            return false
        }
        if let start = cycleStartDate, !CalendarDayPlan.isValidLocalDateKey(start) {
            return false
        }
        return true
    }
}

/// 按具体公历本地日期键（`YYYY-MM-DD`）保存的单日排课（对齐 v3 `SportCalendar` `DayPlan`）。
public struct CalendarDayPlan: Sendable, Codable, Equatable {
    public static let maxSetsPerExercise = 20
    public static let maxRepsPerSet = 100

    public let localDate: String
    public var title: String
    public var note: String
    public var items: [PlanExerciseItem]
    public var isRestDay: Bool

    public init(
        localDate: String,
        title: String = "",
        note: String = "",
        items: [PlanExerciseItem] = [],
        isRestDay: Bool = false
    ) {
        self.localDate = localDate
        self.title = title
        self.note = note
        self.items = items
        self.isRestDay = isRestDay
    }

    public static func restDay(localDate: String, note: String = "") -> CalendarDayPlan {
        CalendarDayPlan(localDate: localDate, title: "", note: note, items: [], isRestDay: true)
    }

    /// 严格校验公历日期键格式 `YYYY-MM-DD`（含月份/日数有效性）。
    public static func isValidLocalDateKey(_ key: String) -> Bool {
        let parts = key.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3,
              parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
              (1970...2100).contains(year), (1...12).contains(month), (1...31).contains(day) else {
            return false
        }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        let comps = DateComponents(year: year, month: month, day: day)
        guard let date = cal.date(from: comps) else { return false }
        let back = cal.dateComponents([.year, .month, .day], from: date)
        return back.year == year && back.month == month && back.day == day
    }

    /// 规范化单日排课；若日期、动作白名单、去重或组次范围不合法则返回 `nil`。
    public func normalized() -> CalendarDayPlan? {
        guard Self.isValidLocalDateKey(localDate) else { return nil }
        let trimmedTitle = isRestDay ? "" : title.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedItems: [PlanExerciseItem]
        if isRestDay {
            normalizedItems = []
        } else {
            var seen = Set<String>()
            var canonicalList: [PlanExerciseItem] = []
            canonicalList.reserveCapacity(items.count)
            for item in items {
                guard let resolved = FreeExerciseCatalog.canonicalJournalID(for: item.exerciseID),
                      seen.insert(resolved.id).inserted,
                      (1...Self.maxSetsPerExercise).contains(item.targetSets),
                      (1...Self.maxRepsPerSet).contains(item.targetRepsMin),
                      item.targetRepsMin <= item.targetRepsMax,
                      item.targetRepsMax <= Self.maxRepsPerSet,
                      item.restSeconds >= 0 else {
                    return nil
                }
                if let load = item.targetLoadValue, (!load.isFinite || load <= 0) {
                    return nil
                }
                canonicalList.append(PlanExerciseItem(
                    id: item.id,
                    exerciseID: resolved.id,
                    targetSets: item.targetSets,
                    targetRepsMin: item.targetRepsMin,
                    targetRepsMax: item.targetRepsMax,
                    targetLoadValue: item.targetLoadValue,
                    targetLoadUnit: item.targetLoadUnit,
                    targetLoadScope: item.targetLoadScope,
                    restSeconds: item.restSeconds
                ))
            }
            normalizedItems = canonicalList
        }
        guard isRestDay || !trimmedTitle.isEmpty || !normalizedItems.isEmpty else {
            return nil
        }
        return CalendarDayPlan(
            localDate: localDate,
            title: trimmedTitle,
            note: trimmedNote,
            items: normalizedItems,
            isRestDay: isRestDay
        )
    }
}

/// 日历级排课账本（带显式清空墓碑 `removedDates`，防默认分化回填已删除日期）。
public struct WorkoutScheduleBook: Sendable, Codable, Equatable {
    public var plans: [String: CalendarDayPlan]
    public var removedDates: Set<String>
    public var revision: Int

    public init(
        plans: [String: CalendarDayPlan] = [:],
        removedDates: Set<String> = [],
        revision: Int = 0
    ) {
        self.plans = plans
        self.removedDates = removedDates
        self.revision = revision
    }
}

public extension WorkoutPlanEngine {
    /// 按用户训练目标为任意连续 7 日（周一至周日 `weekDates`）确定性拟定候选排课，休息日不消耗分化阶段。
    static func proposeCalendarWeek(
        weekDates: [String],
        goals: TrainingGoalsRecord,
        startingFocus: TrainingFocusKind? = nil
    ) throws(TrainingFailure) -> [CalendarDayPlan] {
        guard weekDates.count == 7,
              weekDates.allSatisfy(CalendarDayPlan.isValidLocalDateKey),
              goals.isValid else {
            throw .invalidInput
        }
        let startIdx = startingFocus.flatMap { goals.splitCycle.firstIndex(of: $0) } ?? 0
        let slots = (0..<goals.weeklyDaysGoal).map { 7 * $0 / goals.weeklyDaysGoal }

        return weekDates.enumerated().map { index, dateKey in
            guard let step = slots.firstIndex(of: index) else {
                return CalendarDayPlan.restDay(localDate: dateKey)
            }
            let focus = goals.splitCycle[(startIdx + step) % goals.splitCycle.count]
            let items = focus.defaultExerciseIDs.map { exerciseID in
                PlanExerciseItem(exerciseID: exerciseID, targetSets: 3, targetRepsMin: 8, targetRepsMax: 8)
            }
            return CalendarDayPlan(
                localDate: dateKey,
                title: focus.displayTitle + "训练",
                note: "",
                items: items,
                isRestDay: false
            )
        }
    }
}
