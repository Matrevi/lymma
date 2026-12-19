import Foundation

/// 3D 桌宠五级成长阶位（对齐 `docs/modules/community.md`）。
public enum AvatarPhysiqueTier: Int, CaseIterable, Codable, Sendable, Equatable, Comparable {
    case starter = 1   // 0 – 299 XP
    case active = 2    // 300 – 899 XP
    case toned = 3     // 900 – 1,999 XP
    case athletic = 4  // 2,000 – 3,999 XP
    case peak = 5      // 4,000+ XP

    public static func < (lhs: AvatarPhysiqueTier, rhs: AvatarPhysiqueTier) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    public static func tier(forEffectiveXP xp: Int) -> AvatarPhysiqueTier {
        switch xp {
        case ..<300: return .starter
        case 300..<900: return .active
        case 900..<2_000: return .toned
        case 2_000..<4_000: return .athletic
        default: return .peak
        }
    }

    public var assetPrefix: String { "avatar-tier\(rawValue)" }
}

/// 桌宠 5 态动画枚举（对齐 `assets/avatars/README.md`）。
public enum AvatarPostureMood: String, Codable, Sendable, Equatable {
    case focused = "anim_focused"
    case pumped = "anim_pumped"
    case recovering = "anim_recovering"
    case lowFuel = "anim_lowfuel"
    case exhausted = "anim_exhausted"
}

/// 肌群负荷着色档位（仅作按动作估算参考，绝不宣称损伤或恢复完成）。
public enum MuscleLoadLevel: String, Codable, Sendable, Equatable {
    case neutral
    case amberModerate
    case coralHigh
}

/// 幂等 XP 行为事件（按 `sourceKey + ruleVersion` 去重）。
public struct GrowthXPEvent: Sendable, Codable, Equatable {
    public enum Kind: String, Codable, Sendable, Equatable {
        case confirmedSet            // +25 XP（无纠错 >= 80% 额外 +10 XP）
        case confirmedMeal           // +20 XP（高蛋白/均衡标签额外 +10 XP）
        case dailyProteinTargetMet   // +50 XP（每日限 1 次）
        case dailyQuizAnswered       // +15 XP（每日最多 3 题）
        case plannedRestCheckin      // 活跃保活，不直接加分（连续最多顺延 2 天）
    }

    public let sourceKey: String
    public let ruleVersion: Int
    public let localDate: String // YYYY-MM-DD
    public let kind: Kind
    public let bonusQualified: Bool

    public init(
        sourceKey: String,
        ruleVersion: Int = 1,
        localDate: String,
        kind: Kind,
        bonusQualified: Bool = false
    ) {
        self.sourceKey = sourceKey
        self.ruleVersion = ruleVersion
        self.localDate = localDate
        self.kind = kind
        self.bonusQualified = bonusQualified
    }
}

public struct AvatarGrowthSnapshot: Sendable, Codable, Equatable {
    public let ruleVersion: Int
    public let rawEarnedXP: Int
    public let effectiveXP: Int
    public let currentTier: AvatarPhysiqueTier
    public let peakTierReached: AvatarPhysiqueTier
    public let streakDays: Int
    public let inactiveDays: Int
    public let postureMood: AvatarPostureMood
    public let hasFirstSetHeadband: Bool

    public init(
        ruleVersion: Int = 1,
        rawEarnedXP: Int,
        effectiveXP: Int,
        currentTier: AvatarPhysiqueTier,
        peakTierReached: AvatarPhysiqueTier,
        streakDays: Int,
        inactiveDays: Int,
        postureMood: AvatarPostureMood,
        hasFirstSetHeadband: Bool
    ) {
        self.ruleVersion = ruleVersion
        self.rawEarnedXP = rawEarnedXP
        self.effectiveXP = effectiveXP
        self.currentTier = currentTier
        self.peakTierReached = peakTierReached
        self.streakDays = streakDays
        self.inactiveDays = inactiveDays
        self.postureMood = postureMood
        self.hasFirstSetHeadband = hasFirstSetHeadband
    }
}

/// 五级桌宠成长 XP 幂等累加与久未活跃三阶段衰减/归零引擎（对齐 `docs/modules/community.md`）。
public enum AvatarGrowthEngine {
    public static let graceMaxInactiveDays = 3
    public static let fullResetInactiveDays = 14

    public static func evaluate(
        events: [GrowthXPEvent],
        currentLocalDate: String,
        historicalPeakTier: AvatarPhysiqueTier = .starter,
        historicalFirstSetHeadband: Bool = false
    ) -> AvatarGrowthSnapshot {
        // 1. 按 sourceKey + ruleVersion 幂等去重
        var seenKeys = Set<String>()
        var deduped: [GrowthXPEvent] = []
        for event in events {
            let key = "\(event.ruleVersion)|\(event.sourceKey)"
            if seenKeys.insert(key).inserted {
                deduped.append(event)
            }
        }

        // 按日期分组（只保留可解析 YYYY-MM-DD 的事件）
        var eventsByDay: [Int: [GrowthXPEvent]] = [:]
        for event in deduped {
            guard let dayNum = parseLocalDateDayNumber(event.localDate) else { continue }
            eventsByDay[dayNum, default: []].append(event)
        }

        let currentDayNum = parseLocalDateDayNumber(currentLocalDate) ?? 0
        let sortedDays = eventsByDay.keys.filter { $0 <= currentDayNum }.sorted()

        var rawXP = 0
        var effectiveXP = 0
        var peakTier = historicalPeakTier
        var hasHeadband = historicalFirstSetHeadband
        var streakDays = 0
        var consecutivePureRestDays = 0
        var lastEffectiveActiveDay: Int?

        for dayNum in sortedDays {
            let dayEvents = eventsByDay[dayNum] ?? []
            let hasRealActivity = dayEvents.contains { $0.kind != .plannedRestCheckin }
            let hasPlannedRest = dayEvents.contains { $0.kind == .plannedRestCheckin }

            // 先结算到这一天前的衰减
            if let prevActive = lastEffectiveActiveDay {
                let gap = dayNum - prevActive
                if gap > graceMaxInactiveDays {
                    effectiveXP = applyDecay(startingXP: effectiveXP, inactiveDays: gap)
                    streakDays = 0
                }
            }

            // 计算当日可计入活跃
            let countsAsActive: Bool
            if hasRealActivity {
                consecutivePureRestDays = 0
                countsAsActive = true
            } else if hasPlannedRest && consecutivePureRestDays < 2 {
                consecutivePureRestDays += 1
                countsAsActive = true
            } else {
                countsAsActive = false
            }

            if countsAsActive {
                if let prev = lastEffectiveActiveDay, dayNum - prev == 1 {
                    streakDays += 1
                } else if lastEffectiveActiveDay == nil || (dayNum - (lastEffectiveActiveDay ?? dayNum)) > 1 {
                    streakDays = 1
                }
                lastEffectiveActiveDay = dayNum
            }

            // 连续第 2 天起每日 +5%，上限 1.35x（streakDays >= 8）
            let multiplier = min(1.35, 1.0 + 0.05 * Double(max(0, streakDays - 1)))

            var proteinAwardedToday = false
            var quizCountToday = 0
            var dayBaseXP = 0

            for event in dayEvents {
                switch event.kind {
                case .confirmedSet:
                    hasHeadband = true
                    dayBaseXP += 25 + (event.bonusQualified ? 10 : 0)
                case .confirmedMeal:
                    dayBaseXP += 20 + (event.bonusQualified ? 10 : 0)
                case .dailyProteinTargetMet:
                    if !proteinAwardedToday {
                        proteinAwardedToday = true
                        dayBaseXP += 50
                    }
                case .dailyQuizAnswered:
                    if quizCountToday < 3 {
                        quizCountToday += 1
                        dayBaseXP += 15
                    }
                case .plannedRestCheckin:
                    break
                }
            }

            let awarded = Int((Double(dayBaseXP) * multiplier).rounded(.down))
            rawXP += awarded
            effectiveXP += awarded

            let tierNow = AvatarPhysiqueTier.tier(forEffectiveXP: effectiveXP)
            if tierNow > peakTier {
                peakTier = tierNow
            }
        }

        // 2. 结算从最近活跃日到 currentLocalDate 的衰减（同日重算 100% 确定性）
        let inactiveDays: Int
        if let lastActive = lastEffectiveActiveDay {
            inactiveDays = max(0, currentDayNum - lastActive)
            if inactiveDays > graceMaxInactiveDays {
                effectiveXP = applyDecay(startingXP: effectiveXP, inactiveDays: inactiveDays)
                streakDays = 0
            }
        } else {
            inactiveDays = 0
        }

        let finalTier = AvatarPhysiqueTier.tier(forEffectiveXP: effectiveXP)
        let mood: AvatarPostureMood
        if inactiveDays >= fullResetInactiveDays {
            mood = .exhausted
        } else if inactiveDays > graceMaxInactiveDays {
            mood = .lowFuel
        } else if inactiveDays == 0 && lastEffectiveActiveDay != nil {
            mood = .pumped
        } else if inactiveDays >= 1 {
            mood = .recovering
        } else {
            mood = .focused
        }

        return AvatarGrowthSnapshot(
            rawEarnedXP: rawXP,
            effectiveXP: effectiveXP,
            currentTier: finalTier,
            peakTierReached: max(peakTier, finalTier),
            streakDays: streakDays,
            inactiveDays: inactiveDays,
            postureMood: mood,
            hasFirstSetHeadband: hasHeadband
        )
    }

    /// 精确实现三阶段衰减：
    /// - 0–3 天：宽限不扣；
    /// - 4–13 天：自第 4 天起每多 1 天扣 `max(50, floor(xp * 0.10))`；
    /// - >= 14 天：直接归 0。
    public static func applyDecay(startingXP: Int, inactiveDays: Int) -> Int {
        guard startingXP > 0 else { return 0 }
        if inactiveDays <= graceMaxInactiveDays {
            return startingXP
        }
        if inactiveDays >= fullResetInactiveDays {
            return 0
        }
        var xp = startingXP
        let decayDays = inactiveDays - graceMaxInactiveDays
        for _ in 0..<decayDays {
            let penalty = max(50, Int(floor(Double(xp) * 0.10)))
            xp = max(0, xp - penalty)
        }
        return xp
    }

    private static func parseLocalDateDayNumber(_ ymd: String) -> Int? {
        let parts = ymd.split(separator: "-")
        guard parts.count == 3,
              let year = Int(parts[0]),
              let month = Int(parts[1]),
              let day = Int(parts[2]),
              (1...12).contains(month),
              (1...31).contains(day) else {
            return nil
        }
        let adjustedYear = year - (month <= 2 ? 1 : 0)
        let era = (adjustedYear >= 0 ? adjustedYear : adjustedYear - 399) / 400
        let yearOfEra = adjustedYear - era * 400
        let shiftedMonth = month + (month > 2 ? -3 : 9)
        let dayOfYear = (153 * shiftedMonth + 2) / 5 + day - 1
        let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        return era * 146_097 + dayOfEra - 719_468
    }
}

/// 六维身体状态摘要（本机可重算，缺测值保留 nil 绝不填零，对齐 `docs/modules/body-model.md`）。
public struct BodySnapshot: Sendable, Codable, Equatable {
    public let localDate: String
    public let ruleVersion: Int

    // 1. 每日能量（能量来源只选一次，不重复加单场训练能量）
    public let confirmedIntakeKcal: Double?
    public let activeEnergyKcal: Double?
    public let restingEnergyKcal: Double?
    public let netEnergyBalanceKcal: Double?

    // 2. 营养与饮水
    public let proteinGrams: Double?
    public let proteinAchievementRatio: Double?
    public let waterMilliliters: Int?

    // 3. 分肌群负荷（按 6 大 3D 材质区估算）
    public let muscleZoneSets48h: [AvatarMuscleZone: Int]
    public let muscleZoneLevels: [AvatarMuscleZone: MuscleLoadLevel]
    public let highLoadZones48h: Set<AvatarMuscleZone>

    // 4. 心肺与恢复线索（缺测不填零、不发医学告警）
    public let restingHeartRateBPM: Double?
    public let hrvSDNNMs: Double?
    public let sleepMinutes: Int?

    // 5. 活动与坚持
    public let steps: Int?
    public let effectiveTrainingDaysLast7: Int
    public let streakDays: Int
    public let inactiveDays: Int

    // 6. 长期体态与力量（体脂缺失不算去脂指标）
    public let weightKg: Double?
    public let bodyFatPercent: Double?
    public let leanBodyMassKg: Double?
    public let growth: AvatarGrowthSnapshot
}

public struct BodySnapshotInput: Sendable {
    public let localDate: String
    public let isDayFinished: Bool
    public let confirmedIntakeKcal: Double?
    /// 全天总活动能量（已含当日训练，绝不再叠加单场训练千卡）。
    public let fullDayActiveEnergyKcal: Double?
    public let restingEnergyEstimateKcal: Double?
    public let proteinGrams: Double?
    public let proteinTargetGrams: Double?
    public let waterMilliliters: Int?
    /// 近 48 小时已确认训练组的动作 ID（可重复，每组一条）。
    public let confirmedExerciseIDsLast48h: [String]
    public let restingHeartRateBPM: Double?
    public let hrvSDNNMs: Double?
    public let sleepMinutes: Int?
    public let steps: Int?
    public let effectiveTrainingDaysLast7: Int
    public let weightKg: Double?
    public let bodyFatPercent: Double?
    public let growth: AvatarGrowthSnapshot

    public init(
        localDate: String,
        isDayFinished: Bool,
        confirmedIntakeKcal: Double? = nil,
        fullDayActiveEnergyKcal: Double? = nil,
        restingEnergyEstimateKcal: Double? = nil,
        proteinGrams: Double? = nil,
        proteinTargetGrams: Double? = nil,
        waterMilliliters: Int? = nil,
        confirmedExerciseIDsLast48h: [String] = [],
        restingHeartRateBPM: Double? = nil,
        hrvSDNNMs: Double? = nil,
        sleepMinutes: Int? = nil,
        steps: Int? = nil,
        effectiveTrainingDaysLast7: Int = 0,
        weightKg: Double? = nil,
        bodyFatPercent: Double? = nil,
        growth: AvatarGrowthSnapshot
    ) {
        self.localDate = localDate
        self.isDayFinished = isDayFinished
        self.confirmedIntakeKcal = confirmedIntakeKcal
        self.fullDayActiveEnergyKcal = fullDayActiveEnergyKcal
        self.restingEnergyEstimateKcal = restingEnergyEstimateKcal
        self.proteinGrams = proteinGrams
        self.proteinTargetGrams = proteinTargetGrams
        self.waterMilliliters = waterMilliliters
        self.confirmedExerciseIDsLast48h = confirmedExerciseIDsLast48h
        self.restingHeartRateBPM = restingHeartRateBPM
        self.hrvSDNNMs = hrvSDNNMs
        self.sleepMinutes = sleepMinutes
        self.steps = steps
        self.effectiveTrainingDaysLast7 = effectiveTrainingDaysLast7
        self.weightKg = weightKg
        self.bodyFatPercent = bodyFatPercent
        self.growth = growth
    }
}

public enum BodyModelEngine {
    public static let highLoadSetsThreshold48h = 6

    public static func computeSnapshot(from input: BodySnapshotInput) -> BodySnapshot {
        // 维度 1：仅已结束且三项齐备时算差额，不拿整日静息减半日食物
        let netEnergy: Double?
        if input.isDayFinished,
           let intake = input.confirmedIntakeKcal,
           let active = input.fullDayActiveEnergyKcal,
           let resting = input.restingEnergyEstimateKcal {
            netEnergy = intake - (resting + active)
        } else {
            netEnergy = nil
        }

        // 维度 2：有效正目标才算蛋白达成率
        let par: Double?
        if let protein = input.proteinGrams,
           let target = input.proteinTargetGrams,
           target.isFinite, target > 0 {
            par = protein / target
        } else {
            par = nil
        }

        // 维度 3：按 6 大材质区统计近 48h 组数
        var zoneSets: [AvatarMuscleZone: Int] = [:]
        for zone in AvatarMuscleZone.allCases {
            zoneSets[zone] = 0
        }
        for exerciseID in input.confirmedExerciseIDsLast48h {
            if let zone = FreeExerciseCatalog.primaryZone(for: exerciseID) {
                zoneSets[zone, default: 0] += 1
            }
        }
        var zoneLevels: [AvatarMuscleZone: MuscleLoadLevel] = [:]
        var highLoadZones = Set<AvatarMuscleZone>()
        for zone in AvatarMuscleZone.allCases {
            let count = zoneSets[zone] ?? 0
            if count >= highLoadSetsThreshold48h {
                zoneLevels[zone] = .coralHigh
                highLoadZones.insert(zone)
            } else if count >= 3 {
                zoneLevels[zone] = .amberModerate
            } else {
                zoneLevels[zone] = .neutral
            }
        }

        // 维度 6：体脂缺失不算去脂体重
        let leanMass: Double?
        if let weight = input.weightKg, weight > 0,
           let bf = input.bodyFatPercent, bf >= 0, bf < 100 {
            leanMass = weight * (1.0 - bf / 100.0)
        } else {
            leanMass = nil
        }

        return BodySnapshot(
            localDate: input.localDate,
            ruleVersion: 1,
            confirmedIntakeKcal: input.confirmedIntakeKcal,
            activeEnergyKcal: input.fullDayActiveEnergyKcal,
            restingEnergyKcal: input.restingEnergyEstimateKcal,
            netEnergyBalanceKcal: netEnergy,
            proteinGrams: input.proteinGrams,
            proteinAchievementRatio: par,
            waterMilliliters: input.waterMilliliters,
            muscleZoneSets48h: zoneSets,
            muscleZoneLevels: zoneLevels,
            highLoadZones48h: highLoadZones,
            restingHeartRateBPM: input.restingHeartRateBPM,
            hrvSDNNMs: input.hrvSDNNMs,
            sleepMinutes: input.sleepMinutes,
            steps: input.steps,
            effectiveTrainingDaysLast7: max(0, input.effectiveTrainingDaysLast7),
            streakDays: input.growth.streakDays,
            inactiveDays: input.growth.inactiveDays,
            weightKg: input.weightKg,
            bodyFatPercent: input.bodyFatPercent,
            leanBodyMassKg: leanMass,
            growth: input.growth
        )
    }
}

// MARK: - 墨驰小屋状态派发器（P1-4，对齐 v3 `MochiRoomMoment`）

/// 墨驰小屋光照时段（对齐 v3 `RoomLight`）。
public enum MochiRoomLight: String, CaseIterable, Codable, Sendable, Equatable {
    case day
    case sunset
    case night
}

/// 墨驰小屋 7 项互动活动（对齐 v3 `RoomActivity`）。
public enum MochiRoomActivity: String, CaseIterable, Codable, Sendable, Equatable {
    case mat
    case stretch
    case sleep
    case weights
    case game
    case skip
    case window
}

/// 后端派发给首页墨驰小屋的确定性场景快照。
public struct MochiRoomMomentDecision: Sendable, Codable, Equatable {
    public let light: MochiRoomLight
    public let activity: MochiRoomActivity
    public let reason: String

    public init(light: MochiRoomLight, activity: MochiRoomActivity, reason: String) {
        self.light = light
        self.activity = activity
        self.reason = reason
    }
}

/// 结合本地小时、六维身体状态与当日训练计划，确定性派发墨驰小屋光照与活动。
public enum MochiRoomDispatcher {
    public static func resolve(
        localHour: Int,
        bodySnapshot: BodySnapshot? = nil,
        hasPlannedWorkoutToday: Bool = false,
        isRestDayToday: Bool = false,
        hasCompletedWorkoutToday: Bool = false,
        prefersCardioSkip: Bool = false
    ) -> MochiRoomMomentDecision {
        let hour = ((localHour % 24) + 24) % 24
        let light: MochiRoomLight = switch hour {
        case 7...16: .day
        case 17...19: .sunset
        default: .night
        }

        // 1. 深夜睡眠优先（22:00–06:59）
        if hour < 7 || hour >= 22 {
            return MochiRoomMomentDecision(light: light, activity: .sleep, reason: "night_rest")
        }

        // 2. 晨间伸展（07:00–07:59）
        if hour == 7 {
            return MochiRoomMomentDecision(light: light, activity: .stretch, reason: "morning_stretch")
        }

        // 3. 若用户当日已完成训练，展示垫上待机或窗边放松
        if hasCompletedWorkoutToday {
            let activity: MochiRoomActivity = hour >= 19 ? .window : .mat
            return MochiRoomMomentDecision(light: light, activity: activity, reason: "post_workout_recovery")
        }

        // 4. 明确为计划休息日：午间/晚间展示轻松休闲活动，不催练
        if isRestDayToday {
            let activity: MochiRoomActivity = (12...13).contains(hour) || hour == 21 ? .game : .window
            return MochiRoomMomentDecision(light: light, activity: activity, reason: "planned_rest_day")
        }

        // 5. 当日有待完成训练计划且处于常规锻炼黄金窗（17:00–18:59）
        if hasPlannedWorkoutToday && (17...18).contains(hour) {
            let activity: MochiRoomActivity = prefersCardioSkip ? .skip : .weights
            return MochiRoomMomentDecision(light: light, activity: activity, reason: "planned_workout_window")
        }

        // 6. 结合桌宠情绪线索（若处于低能量或疲惫态则倾向窗边休息）
        if let mood = bodySnapshot?.growth.postureMood,
           mood == .exhausted || mood == .lowFuel {
            return MochiRoomMomentDecision(light: light, activity: .window, reason: "gentle_recovery_cue")
        }

        // 7. 默认按 v3 常规作息回退
        let fallbackActivity: MochiRoomActivity = switch hour {
        case 8...11, 14...16: .mat
        case 12...13, 21: .game
        case 17...18: .weights
        default: .window
        }
        return MochiRoomMomentDecision(light: light, activity: fallbackActivity, reason: "default_schedule")
    }
}
