import Foundation
import TrainingCore

/// 端侧隐私防火墙：严格按白名单从本地受保护存储投影脱敏上下文给 Personal Agent。
///
/// 隐私不变量（可由单元测试强断言验证）：
/// - 绝不序列化心率、精确体重、体脂率、身高年龄、HealthKit UUID、照片原图、原始腕部波形或私人日记正文；
/// - 仅输出脱敏目标、周频次、器械环境、避开部位枚举、近 7 天各肌群已确认组数、近 48h 高负荷肌群、
///   计划/购物车版本与动作 ID，以及经本机 `DietaryPreferences` 预筛后的安全菜谱 ID。
struct AgentContextProjector: Sendable {
    private let journal: any PhoneJournal
    private let planStore: any PhonePlanStore
    private let nutritionStore: any PhoneNutritionStore
    private let now: @Sendable () -> Date

    init(
        journal: any PhoneJournal,
        planStore: any PhonePlanStore,
        nutritionStore: any PhoneNutritionStore,
        now: @escaping @Sendable () -> Date = { .now }
    ) {
        self.journal = journal
        self.planStore = planStore
        self.nutritionStore = nutritionStore
        self.now = now
    }

    func project(
        timeZone: TimeZone = .current,
        mealSlot: MealSlot = .dinner
    ) async throws(TrainingFailure) -> DesensitizedAgentContext {
        let currentDate = now()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone

        let localDate = Self.localDateString(from: currentDate, calendar: calendar)
        let localHour = calendar.component(.hour, from: currentDate)

        let profile = try await planStore.profile()
        let weeklyPlan = try await planStore.weeklyPlan()
        let cart = try await planStore.cart()
        let dietPrefs = try await nutritionStore.preferences()
        let safeRecipes = try await nutritionStore.recommendRecipes(for: mealSlot, goal: profile.goal)

        // 仅拉取近 7 天已确认组统计肌群组数与 48h 高负荷，绝不导出明细备注或健康读数
        let sevenDaysAgo = calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: currentDate)) ?? currentDate
        let interval = DateInterval(start: sevenDaysAgo, end: currentDate.addingTimeInterval(60))
        let sets = try await journal.sets(in: interval)
        let cutoff48h = currentDate.addingTimeInterval(-48 * 3600)

        var muscleSets7d: [String: Int] = [:]
        var recent48hExerciseIDs: [String] = []
        var activeDays = Set<String>()

        for saved in sets where saved.confirmedReps > 0 {
            let dayKey = Self.localDateString(from: saved.draft.finishedAt, calendar: calendar)
            activeDays.insert(dayKey)
            if let zone = FreeExerciseCatalog.primaryZone(for: saved.draft.exerciseID) {
                muscleSets7d[zone.rawValue, default: 0] += 1
            }
            if saved.draft.finishedAt >= cutoff48h {
                recent48hExerciseIDs.append(saved.draft.exerciseID)
            }
        }

        let growth = AvatarGrowthEngine.evaluate(events: [], currentLocalDate: localDate)
        let bodySnap = BodyModelEngine.computeSnapshot(
            from: BodySnapshotInput(
                localDate: localDate,
                isDayFinished: false,
                confirmedExerciseIDsLast48h: recent48hExerciseIDs,
                effectiveTrainingDaysLast7: activeDays.count,
                growth: growth
            )
        )

        var allowedIDs = Set(ExerciseCatalog.all.map(\.id))
        for item in cart.items {
            allowedIDs.insert(item.exerciseID)
        }
        for day in weeklyPlan.days {
            for item in day.items {
                allowedIDs.insert(item.exerciseID)
            }
        }

        return DesensitizedAgentContext(
            goal: profile.goal,
            daysPerWeek: profile.daysPerWeek,
            experience: profile.experience,
            equipmentEnvironment: profile.equipmentEnvironment,
            avoidZones: profile.avoidZones.map(\.rawValue).sorted(),
            recent7dMuscleSets: muscleSets7d,
            highLoadZones48h: bodySnap.highLoadZones48h.map(\.rawValue).sorted(),
            activeTrainingDaysLast7: activeDays.count,
            weeklyPlanRevision: weeklyPlan.revision,
            cartRevision: cart.revision,
            cartExerciseIDs: cart.items.map(\.exerciseID),
            allowedExerciseIDs: allowedIDs.sorted(),
            safeCandidateRecipeIDs: safeRecipes.map(\.id),
            excludedAllergens: dietPrefs.excludedAllergens.map(\.rawValue).sorted(),
            localDate: localDate,
            localHour: localHour
        )
    }

    static func localDateString(from date: Date, calendar: Calendar) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        let year = comps.year ?? 1970
        let month = comps.month ?? 1
        let day = comps.day ?? 1
        return String(format: "%04d-%02d-%02d", year, month, day)
    }
}
