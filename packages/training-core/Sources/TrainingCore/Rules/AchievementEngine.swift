import Foundation

/// 首期 13 枚成就徽章标识（对齐 `assets/badges/achievements/README.md`，按两位编号匹配）。
public enum AchievementID: String, CaseIterable, Codable, Sendable, Equatable, Hashable, Comparable {
    case badge01 = "badge-01"
    case badge02 = "badge-02"
    case badge03 = "badge-03"
    case badge04 = "badge-04"
    case badge05 = "badge-05"
    case badge06 = "badge-06"
    case badge07 = "badge-07"
    case badge08 = "badge-08"
    case badge09 = "badge-09"
    case badge10 = "badge-10"
    case badge11 = "badge-11"
    case badge12 = "badge-12"
    case badge13 = "badge-13"

    public static let ordinary: [AchievementID] = [
        .badge01, .badge02, .badge03, .badge04, .badge05, .badge06,
        .badge07, .badge08, .badge09, .badge10, .badge11, .badge12
    ]

    public static func < (lhs: AchievementID, rhs: AchievementID) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

public enum AchievementRarity: String, Codable, Sendable, Equatable {
    case r = "R"
    case sr = "SR"
    case ssr = "SSR"
    case ur = "UR"
    case ex = "EX"
}

public struct AchievementDefinition: Sendable, Codable, Equatable {
    public let id: AchievementID
    public let title: String
    public let avatarID: String
    public let rarity: AchievementRarity
    public let targetValue: Int
    public let unlockCopy: String
    public let isHidden: Bool

    public init(
        id: AchievementID,
        title: String,
        avatarID: String,
        rarity: AchievementRarity,
        targetValue: Int,
        unlockCopy: String,
        isHidden: Bool
    ) {
        self.id = id
        self.title = title
        self.avatarID = avatarID
        self.rarity = rarity
        self.targetValue = targetValue
        self.unlockCopy = unlockCopy
        self.isHidden = isHidden
    }
}

public enum AchievementCatalog {
    public static let all: [AchievementDefinition] = [
        AchievementDefinition(
            id: .badge01, title: "一键开燃", avatarID: "01", rarity: .r, targetValue: 300,
            unlockCopy: "拖延症下线，运动细胞已激活！", isHidden: false
        ),
        AchievementDefinition(
            id: .badge02, title: "三刷玩家", avatarID: "02", rarity: .r, targetValue: 3,
            unlockCopy: "一周见你三次，有点上瘾了吧？", isHidden: false
        ),
        AchievementDefinition(
            id: .badge03, title: "心跳打碟机", avatarID: "03", rarity: .r, targetValue: 300,
            unlockCopy: "心率拉满，今天的 BGM 是自己的心跳。", isHidden: false
        ),
        AchievementDefinition(
            id: .badge04, title: "肩上造浪", avatarID: "04", rarity: .sr, targetValue: 150,
            unlockCopy: "这肩膀，越来越有撑场面的实力了。", isHidden: false
        ),
        AchievementDefinition(
            id: .badge05, title: "核心锁定", avatarID: "05", rarity: .sr, targetValue: 600,
            unlockCopy: "世界可以晃，你的核心不行。", isHidden: false
        ),
        AchievementDefinition(
            id: .badge06, title: "麒麟臂觉醒", avatarID: "06", rarity: .sr, targetValue: 200,
            unlockCopy: "短袖开始感受到压力了。", isHidden: false
        ),
        AchievementDefinition(
            id: .badge07, title: "反重力少女", avatarID: "07", rarity: .sr, targetValue: 1_000,
            unlockCopy: "地心引力申请添加你为好友，你拒绝了。", isHidden: false
        ),
        AchievementDefinition(
            id: .badge08, title: "人间小弹簧", avatarID: "08", rarity: .sr, targetValue: 300,
            unlockCopy: "蹲了300次，弹性配置已升级！", isHidden: false
        ),
        AchievementDefinition(
            id: .badge09, title: "破风玩家", avatarID: "09", rarity: .ssr, targetValue: 20_000,
            unlockCopy: "20公里到账，风都快追不上你了。", isHidden: false
        ),
        AchievementDefinition(
            id: .badge10, title: "爆燃模式", avatarID: "10", rarity: .ssr, targetValue: 100,
            unlockCopy: "100个波比跳？你身上是不是装了发动机？", isHidden: false
        ),
        AchievementDefinition(
            id: .badge11, title: "自律外挂", avatarID: "11", rarity: .ssr, targetValue: 4,
            unlockCopy: "连续四周在线，你偷偷开挂了吧！", isHidden: false
        ),
        AchievementDefinition(
            id: .badge12, title: "六边形战马", avatarID: "12", rarity: .ur, targetValue: 30,
            unlockCopy: "力量、耐力、坚持……你还有多少隐藏技能？", isHidden: false
        ),
        AchievementDefinition(
            id: .badge13, title: "马力全开", avatarID: AvatarProfileCatalog.defaultMascotID, rarity: .ex, targetValue: 12,
            unlockCopy: "别人还在找健身搭子，你已经集齐了一支战队。", isHidden: true
        )
    ]

    private static let byID: [AchievementID: AchievementDefinition] = Dictionary(
        uniqueKeysWithValues: all.map { ($0.id, $0) }
    )

    public static func definition(for id: AchievementID) -> AchievementDefinition {
        byID[id]!
    }
}

/// 单场有效训练输入（以 `sourceID` 去重，防手机与手表重复同步）。
public struct AchievementWorkoutSample: Sendable, Codable, Equatable {
    public let sourceID: UUID
    public let performedAt: Date
    public let durationSeconds: Int

    public init(sourceID: UUID, performedAt: Date, durationSeconds: Int) {
        self.sourceID = sourceID
        self.performedAt = performedAt
        self.durationSeconds = durationSeconds
    }
}

/// 已确认的动作计量输入（以 `sourceID` 去重，覆盖次数、时长秒数、距离米数）。
public struct AchievementExerciseSample: Sendable, Codable, Equatable {
    public let sourceID: UUID
    public let performedAt: Date
    public let exerciseID: String
    public let reps: Int?
    public let durationSeconds: Int?
    public let distanceMeters: Double?

    public init(
        sourceID: UUID,
        performedAt: Date,
        exerciseID: String,
        reps: Int? = nil,
        durationSeconds: Int? = nil,
        distanceMeters: Double? = nil
    ) {
        self.sourceID = sourceID
        self.performedAt = performedAt
        self.exerciseID = exerciseID
        self.reps = reps
        self.durationSeconds = durationSeconds
        self.distanceMeters = distanceMeters
    }
}

public struct AchievementProgress: Sendable, Codable, Equatable {
    public let id: AchievementID
    public let currentValue: Int
    public let targetValue: Int
    public let isUnlocked: Bool

    public init(id: AchievementID, currentValue: Int, targetValue: Int, isUnlocked: Bool) {
        self.id = id
        self.currentValue = currentValue
        self.targetValue = targetValue
        self.isUnlocked = isUnlocked
    }
}

public struct AchievementEvaluation: Sendable, Equatable {
    public let progress: [AchievementID: AchievementProgress]
    public let unlocked: Set<AchievementID>
    public let newlyUnlocked: [AchievementID]
    public let effectiveTrainingDays: Int
    public let distinctExerciseCount: Int

    public init(
        progress: [AchievementID: AchievementProgress],
        unlocked: Set<AchievementID>,
        newlyUnlocked: [AchievementID],
        effectiveTrainingDays: Int,
        distinctExerciseCount: Int
    ) {
        self.progress = progress
        self.unlocked = unlocked
        self.newlyUnlocked = newlyUnlocked
        self.effectiveTrainingDays = effectiveTrainingDays
        self.distinctExerciseCount = distinctExerciseCount
    }
}

/// 13 枚运动成就徽章确定性判定引擎。
/// 规则对齐 `assets/badges/achievements/README.md`：
/// - 有效训练日：同一本地日累计有效训练 >= 300 秒计 1 天，每日最多 1 次；
/// - 01 需单次 >= 300 秒；02 使用滚动 7 日窗口；11 按周一至周日连续 4 个自然周；
/// - 12 需累计 >= 30 有效训练日且 >= 5 种不同动作；13 集齐 01–12 自动解锁；
/// - 已解锁徽章永久保留不回退。
public enum AchievementEngine {
    public static let effectiveDayThresholdSeconds = 300
    public static let badge12MinimumDistinctExercises = 5

    public static func evaluate(
        workouts: [AchievementWorkoutSample],
        exercises: [AchievementExerciseSample],
        existingUnlocked: Set<AchievementID> = [],
        timeZone: TimeZone = .current
    ) -> AchievementEvaluation {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone

        // 1. 训练时长按 sourceID 去重
        var seenWorkouts = Set<UUID>()
        var maxSingleSessionSeconds = 0
        var dailyDurationSeconds: [Int: Int] = [:]

        for sample in workouts {
            guard sample.durationSeconds > 0, seenWorkouts.insert(sample.sourceID).inserted else {
                continue
            }
            if sample.durationSeconds > maxSingleSessionSeconds {
                maxSingleSessionSeconds = sample.durationSeconds
            }
            let dayIndex = localDayIndex(for: sample.performedAt, calendar: calendar)
            dailyDurationSeconds[dayIndex, default: 0] += sample.durationSeconds
        }

        // 2. 动作样本按 sourceID 去重并累计次数/秒数/米数
        var seenExercises = Set<UUID>()
        var totalJumpingJacks = 0
        var totalShoulderPress = 0
        var totalPlankSeconds = 0
        var totalBicepCurls = 0
        var totalJumpRope = 0
        var totalBodyweightSquats = 0
        var totalRunningMeters: Double = 0
        var totalBurpees = 0
        var distinctExerciseIDs = Set<String>()

        for sample in exercises {
            guard ExerciseCatalog.isSupported(sample.exerciseID),
                  seenExercises.insert(sample.sourceID).inserted else {
                continue
            }
            var hasPositiveValue = false

            if let reps = sample.reps, reps > 0 {
                hasPositiveValue = true
                switch sample.exerciseID {
                case "jumping_jack":
                    totalJumpingJacks += reps
                case "dumbbell_shoulder_press":
                    totalShoulderPress += reps
                case "dumbbell_bicep_curl":
                    totalBicepCurls += reps
                case "jump_rope":
                    totalJumpRope += reps
                case ExerciseCatalog.bodyweightSquatID:
                    totalBodyweightSquats += reps
                case "burpee":
                    totalBurpees += reps
                default:
                    break
                }
            }

            if let duration = sample.durationSeconds, duration > 0 {
                hasPositiveValue = true
                if sample.exerciseID == "plank" {
                    totalPlankSeconds += duration
                }
            }

            if let distance = sample.distanceMeters, distance.isFinite, distance > 0 {
                hasPositiveValue = true
                if sample.exerciseID == "outdoor_running" {
                    totalRunningMeters += distance
                }
            }

            if hasPositiveValue {
                distinctExerciseIDs.insert(sample.exerciseID)
            }
        }

        // 3. 计算有效训练日、滚动 7 日最大训练日数、连续自然周（周一至周日）
        let effectiveDays = dailyDurationSeconds
            .filter { $0.value >= effectiveDayThresholdSeconds }
            .map(\.key)
            .sorted()

        let bestRolling7DayCount = maxDaysInRolling7DayWindow(effectiveDays)
        let bestConsecutiveNaturalWeeks = maxConsecutiveQualifiedWeeks(
            effectiveDays,
            minDaysPerWeek: 3
        )
        let totalRunningMetersInt = Int(floor(totalRunningMeters))

        // 4. 逐项评估 01–12，叠加历史永久已解锁集合
        var unlocked = existingUnlocked
        var progressMap: [AchievementID: AchievementProgress] = [:]

        func record(_ id: AchievementID, current: Int, conditionMet: Bool) {
            let def = AchievementCatalog.definition(for: id)
            let isUnlocked = unlocked.contains(id) || conditionMet
            if isUnlocked {
                unlocked.insert(id)
            }
            let reportedCurrent = isUnlocked ? max(current, def.targetValue) : min(current, def.targetValue)
            progressMap[id] = AchievementProgress(
                id: id,
                currentValue: reportedCurrent,
                targetValue: def.targetValue,
                isUnlocked: isUnlocked
            )
        }

        record(.badge01, current: maxSingleSessionSeconds, conditionMet: maxSingleSessionSeconds >= 300)
        record(.badge02, current: bestRolling7DayCount, conditionMet: bestRolling7DayCount >= 3)
        record(.badge03, current: totalJumpingJacks, conditionMet: totalJumpingJacks >= 300)
        record(.badge04, current: totalShoulderPress, conditionMet: totalShoulderPress >= 150)
        record(.badge05, current: totalPlankSeconds, conditionMet: totalPlankSeconds >= 600)
        record(.badge06, current: totalBicepCurls, conditionMet: totalBicepCurls >= 200)
        record(.badge07, current: totalJumpRope, conditionMet: totalJumpRope >= 1_000)
        record(.badge08, current: totalBodyweightSquats, conditionMet: totalBodyweightSquats >= 300)
        record(.badge09, current: totalRunningMetersInt, conditionMet: totalRunningMeters >= 20_000.0)
        record(.badge10, current: totalBurpees, conditionMet: totalBurpees >= 100)
        record(.badge11, current: bestConsecutiveNaturalWeeks, conditionMet: bestConsecutiveNaturalWeeks >= 4)

        let badge12Met = effectiveDays.count >= 30 && distinctExerciseIDs.count >= badge12MinimumDistinctExercises
        record(.badge12, current: effectiveDays.count, conditionMet: badge12Met)

        // 5. 第 13 枚隐藏 EX 徽章：仅看 01–12 是否全部集齐，不把自身计入条件
        let ordinaryUnlockedCount = AchievementID.ordinary.filter { unlocked.contains($0) }.count
        record(.badge13, current: ordinaryUnlockedCount, conditionMet: ordinaryUnlockedCount == AchievementID.ordinary.count)

        let newlyUnlocked = unlocked
            .subtracting(existingUnlocked)
            .sorted()

        return AchievementEvaluation(
            progress: progressMap,
            unlocked: unlocked,
            newlyUnlocked: newlyUnlocked,
            effectiveTrainingDays: effectiveDays.count,
            distinctExerciseCount: distinctExerciseIDs.count
        )
    }

    /// 将给定时间映射为该时区下自 1970-01-01 起的连续整数天序号（1970-01-01 为 0，周四）。
    private static func localDayIndex(for date: Date, calendar: Calendar) -> Int {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        let year = comps.year ?? 1970
        let month = comps.month ?? 1
        let day = comps.day ?? 1
        return daysFromCivil(year: year, month: month, day: day)
    }

    /// Howard Hinnant 公历日期到 Unix 天序号的精确纯数学算法，跨年/闰年零偏差。
    private static func daysFromCivil(year: Int, month: Int, day: Int) -> Int {
        let adjustedYear = year - (month <= 2 ? 1 : 0)
        let era = (adjustedYear >= 0 ? adjustedYear : adjustedYear - 399) / 400
        let yearOfEra = adjustedYear - era * 400
        let shiftedMonth = month + (month > 2 ? -3 : 9)
        let dayOfYear = (153 * shiftedMonth + 2) / 5 + day - 1
        let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        return era * 146_097 + dayOfEra - 719_468
    }

    private static func maxDaysInRolling7DayWindow(_ sortedUniqueDays: [Int]) -> Int {
        guard !sortedUniqueDays.isEmpty else { return 0 }
        var left = 0
        var best = 0
        for right in sortedUniqueDays.indices {
            while sortedUniqueDays[right] - sortedUniqueDays[left] > 6 {
                left += 1
            }
            best = max(best, right - left + 1)
        }
        return best
    }

    /// 按自然周（周一至周日）统计连续达标周数。
    /// 1970-01-01（dayIndex = 0）为周四（周一偏移 3），因此周一偏移量 = ((dayIndex + 3) % 7 + 7) % 7。
    private static func maxConsecutiveQualifiedWeeks(_ sortedUniqueDays: [Int], minDaysPerWeek: Int) -> Int {
        guard !sortedUniqueDays.isEmpty else { return 0 }
        var weekCounts: [Int: Int] = [:]
        for day in sortedUniqueDays {
            let offsetFromMonday = ((day + 3) % 7 + 7) % 7
            let mondayDayIndex = day - offsetFromMonday
            weekCounts[mondayDayIndex, default: 0] += 1
        }
        let qualifiedMondays = weekCounts
            .filter { $0.value >= minDaysPerWeek }
            .map(\.key)
            .sorted()

        guard !qualifiedMondays.isEmpty else { return 0 }
        var bestStreak = 1
        var currentStreak = 1
        for idx in 1..<qualifiedMondays.count {
            if qualifiedMondays[idx] - qualifiedMondays[idx - 1] == 7 {
                currentStreak += 1
                bestStreak = max(bestStreak, currentStreak)
            } else {
                currentStreak = 1
            }
        }
        return bestStreak
    }
}
