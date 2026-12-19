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
    private let bodyMetricsStore: (any PhoneBodyMetricsStore)?
    private let now: @Sendable () -> Date

    init(
        journal: any PhoneJournal,
        planStore: any PhonePlanStore,
        nutritionStore: any PhoneNutritionStore,
        bodyMetricsStore: (any PhoneBodyMetricsStore)? = nil,
        now: @escaping @Sendable () -> Date = { .now }
    ) {
        self.journal = journal
        self.planStore = planStore
        self.nutritionStore = nutritionStore
        self.bodyMetricsStore = bodyMetricsStore
        self.now = now
    }

    func project(
        timeZone: TimeZone = .current,
        mealSlot: TrainingCore.MealSlot = .dinner
    ) async throws(TrainingFailure) -> DesensitizedAgentContext {
        let currentDate = now()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone

        let localDate = Self.localDateString(from: currentDate, calendar: calendar)
        let localHour = calendar.component(.hour, from: currentDate)
        let rawWeekday = calendar.component(.weekday, from: currentDate) // 1=Sun .. 7=Sat
        let isoWeekday = ((rawWeekday + 5) % 7) + 1 // 1=Mon .. 7=Sun

        let profile = try await planStore.profile()
        let weeklyPlan = try await planStore.weeklyPlan()
        let cart = try await planStore.cart()
        let calendarBook = try await planStore.calendarSchedule()
        let dietPrefs = try await nutritionStore.preferences()

        // 汇总全 5 个餐次经本机过敏原/纯素预筛后的安全候选菜谱 ID（保持目标推荐优先级且去重）
        var safeRecipeIDs: [String] = []
        var seenRecipes = Set<String>()
        var slotsToScan: [TrainingCore.MealSlot] = [mealSlot]
        for slot in TrainingCore.MealSlot.allCases where slot != mealSlot {
            slotsToScan.append(slot)
        }
        for slot in slotsToScan {
            let candidates = try await nutritionStore.recommendRecipes(for: slot, goal: profile.goal)
            for recipe in candidates where seenRecipes.insert(recipe.id).inserted {
                safeRecipeIDs.append(recipe.id)
            }
        }

        // 拉取近 30 天已确认组统计 7/30 天肌群组数、48h 高负荷与近 14 天活跃天数，绝不导出明细备注或健康读数
        let thirtyDaysAgo = calendar.date(byAdding: .day, value: -29, to: calendar.startOfDay(for: currentDate)) ?? currentDate
        let fourteenDaysAgo = calendar.date(byAdding: .day, value: -13, to: calendar.startOfDay(for: currentDate)) ?? currentDate
        let sevenDaysAgo = calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: currentDate)) ?? currentDate
        let interval30d = DateInterval(start: thirtyDaysAgo, end: currentDate.addingTimeInterval(60))
        let sets30d = try await journal.sets(in: interval30d)
        let cutoff48h = currentDate.addingTimeInterval(-48 * 3600)

        var muscleSets7d: [String: Int] = [:]
        var muscleSets30d: [String: Int] = [:]
        var muscleZoneSets30d: [AvatarMuscleZone: Int] = [:]
        var recent48hExerciseIDs: [String] = []
        var activeDays7 = Set<String>()
        var activeDays14 = Set<String>()

        for saved in sets30d where saved.confirmedReps > 0 {
            let finished = saved.draft.finishedAt
            let dayKey = Self.localDateString(from: finished, calendar: calendar)
            if let zone = FreeExerciseCatalog.primaryZone(for: saved.draft.exerciseID) {
                muscleSets30d[zone.rawValue, default: 0] += 1
                muscleZoneSets30d[zone, default: 0] += 1
                if finished >= sevenDaysAgo {
                    muscleSets7d[zone.rawValue, default: 0] += 1
                }
            }
            if finished >= sevenDaysAgo {
                activeDays7.insert(dayKey)
            }
            if finished >= fourteenDaysAgo {
                activeDays14.insert(dayKey)
            }
            if finished >= cutoff48h {
                recent48hExerciseIDs.append(saved.draft.exerciseID)
            }
        }

        let muscleBalance = TrainingInsightEngine.evaluateMuscleBalance(
            zoneSets: muscleZoneSets30d,
            avoidZones: profile.avoidZones
        )

        // 本机端侧计算脱敏平台期与热量平衡档位（绝不上传精确体重、体脂或热量数字）
        let storedMetrics = (try? await bodyMetricsStore?.allRecords()) ?? []
        let bodyInputs = storedMetrics.map {
            DailyBodyMetricInput(
                localDate: $0.localDate,
                weightKg: $0.weightKg,
                bodyFatPercent: $0.bodyFatPercent,
                activeEnergyKcal: $0.activeEnergyKcal
            )
        }
        let recentDateKeys7 = TrainingAnalyticsEngine.windowDateKeys(endingAt: localDate, count: 7)
        var recentIntakes: [Double] = []
        for dateKey in recentDateKeys7 {
            if let summary = try? await nutritionStore.optionalDailySummary(for: dateKey),
               let kcal = summary.totalKcal, kcal > 0 {
                recentIntakes.append(kcal)
            }
        }
        let calorieGoal = try? await nutritionStore.dailyCalorieGoal()
        let plateauAssessment = TrainingInsightEngine.evaluatePlateau(
            todayLocalDate: localDate,
            bodyMetrics: bodyInputs,
            activeTrainingDaysLast14: activeDays14.count,
            recentDailyIntakeKcal: recentIntakes,
            dailyCalorieGoal: calorieGoal
        )

        let growth = AvatarGrowthEngine.evaluate(events: [], currentLocalDate: localDate)
        let bodySnap = BodyModelEngine.computeSnapshot(
            from: BodySnapshotInput(
                localDate: localDate,
                isDayFinished: false,
                confirmedExerciseIDsLast48h: recent48hExerciseIDs,
                effectiveTrainingDaysLast7: activeDays7.count,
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
            recent30dMuscleSets: muscleSets30d,
            undertrainedZones: muscleBalance.undertrainedZones.map(\.rawValue),
            plateauStatus: plateauAssessment.status.rawValue,
            calorieBalanceBand: plateauAssessment.calorieBand.rawValue,
            highLoadZones48h: bodySnap.highLoadZones48h.map(\.rawValue).sorted(),
            activeTrainingDaysLast7: activeDays7.count,
            weeklyPlanRevision: weeklyPlan.revision,
            cartRevision: cart.revision,
            calendarScheduleRevision: calendarBook.revision,
            cartExerciseIDs: cart.items.map(\.exerciseID),
            allowedExerciseIDs: allowedIDs.sorted(),
            safeCandidateRecipeIDs: safeRecipeIDs,
            excludedAllergens: dietPrefs.excludedAllergens.map(\.rawValue).sorted(),
            localDate: localDate,
            localHour: localHour,
            localWeekday: isoWeekday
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
