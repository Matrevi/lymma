import Foundation
import TrainingCore

/// 端侧隐私防火墙：严格按白名单从本地受保护存储投影脱敏上下文给 Personal Agent。
///
/// 隐私不变量（可由单元测试强断言验证）：
/// - 绝不序列化心率、精确体重、体脂率、身高年龄、HealthKit UUID、照片原图、原始腕部波形或私人日记正文；
/// - 仅输出脱敏目标、周频次、器械环境、避开部位枚举、近 7 天各肌群已确认组数、训练度组数、档位与来源、近 48h 高负荷肌群、
///   周计划版本与动作 ID、按需提供的今日训练日历摘要，以及经本机 `DietaryPreferences` 预筛后的安全菜谱 ID。
struct AgentContextProjector: Sendable {
    private let journal: any PhoneJournal
    private let planStore: any PhonePlanStore
    private let nutritionStore: any PhoneNutritionStore
    private let bodyMetricsStore: (any PhoneBodyMetricsStore)?
    private let trainingGoals: @MainActor @Sendable () -> TrainingGoals?
    private let now: @Sendable () -> Date

    init(
        journal: any PhoneJournal,
        planStore: any PhonePlanStore,
        nutritionStore: any PhoneNutritionStore,
        bodyMetricsStore: (any PhoneBodyMetricsStore)? = nil,
        trainingGoals: @escaping @MainActor @Sendable () -> TrainingGoals? = { nil },
        now: @escaping @Sendable () -> Date = { .now }
    ) {
        self.journal = journal
        self.planStore = planStore
        self.nutritionStore = nutritionStore
        self.bodyMetricsStore = bodyMetricsStore
        self.trainingGoals = trainingGoals
        self.now = now
    }

    func project(
        timeZone: TimeZone = .current,
        mealSlot: TrainingCore.MealSlot = .dinner,
        prompt: String = ""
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
        // 区分尚未建立肌群记录、训练已经过期和日记不可读。原始记录只在本机使用。
        let interval = DateInterval(start: .distantPast, end: currentDate.addingTimeInterval(1))
        let records = try? await journal.sets(in: interval)
        var todayCalendar: AgentTodayCalendar?
        if Self.needsTodayCalendar(prompt) {
            // 与健康日历一致，显式训练或休息优先，其次才是用户已设置的分化循环。
            if let plan = calendarBook.plans[localDate] {
                let ids = plan.items.map(\.exerciseID).filter { ExerciseCatalog.definition(for: $0) != nil }
                todayCalendar = .init(localDate: localDate, status: plan.isRestDay ? "rest" : "training",
                                      exerciseIDs: Array(ids.prefix(8)))
            } else if let goals = await trainingGoals() {
                if let records {
                    let focus = WeekProgress(records, on: currentDate, goals: goals, calendar: calendar).focus
                    todayCalendar = .init(localDate: localDate, status: "training",
                                          exerciseIDs: focus.exercises.map(\.canonicalExerciseID))
                }
            } else {
                todayCalendar = .init(localDate: localDate, status: "empty", exerciseIDs: [])
            }
        }
        let confirmed = records.map { SportHistory.confirmedSets($0, through: currentDate) }
        let progress = FitnessReport.MuscleProgress(confirmed: confirmed, day: currentDate, now: currentDate,
                                                     calendar: calendar, plannedRest: calendarBook.plans[localDate]?.isRestDay == true)
        let levels = progress.planningLevels
        let sets30d = (confirmed ?? []).filter { $0.draft.finishedAt >= thirtyDaysAgo }
        let cutoff48h = currentDate.addingTimeInterval(-48 * 3600)

        var muscleSets30d: [String: Int] = [:]
        var muscleZoneSets30d: [AvatarMuscleZone: Int] = [:]
        var recent48hExerciseIDs: [String] = []
        var activeDays7 = Set<String>()
        var activeDays14 = Set<String>()

        for saved in sets30d {
            let finished = saved.draft.finishedAt
            let dayKey = Self.localDateString(from: finished, calendar: calendar)
            if let zone = FitnessReport.Movement.primaryZone(for: saved.draft.exerciseID) {
                muscleSets30d[zone.rawValue, default: 0] += 1
                muscleZoneSets30d[zone, default: 0] += 1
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
        let trend = await FatLossTrend.load(
            endingAt: localDate, bodyMetricsStore: bodyMetricsStore,
            nutritionStore: nutritionStore, activeTrainingDaysLast14: activeDays14.count, timeZone: timeZone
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
            recent7dMuscleSets: progress.confirmedCounts,
            muscleLoadSets: progress.planningCounts,
            muscleLoadLevels: levels,
            muscleLoadSource: levels == nil ? nil : progress.source.rawValue,
            recent30dMuscleSets: muscleSets30d,
            undertrainedZones: muscleBalance.undertrainedZones.map(\.rawValue),
            plateauStatus: (trend?.assessment.status ?? .insufficientData).rawValue,
            calorieBalanceBand: (trend?.assessment.calorieBand ?? .unknown).rawValue,
            trackedBodyDaysLast28: trend?.trackedBodyDaysLast28,
            activeTrainingDaysLast14: trend?.assessment.activeTrainingDaysLast14,
            trackedIntakeDaysLast7: trend?.trackedIntakeDaysLast7,
            highLoadZones48h: bodySnap.highLoadZones48h.map(\.rawValue).sorted(),
            activeTrainingDaysLast7: activeDays7.count,
            weeklyPlanRevision: weeklyPlan.revision,
            calendarScheduleRevision: calendarBook.revision,
            todayCalendar: todayCalendar,
            allowedExerciseIDs: allowedIDs.sorted(),
            safeCandidateRecipeIDs: safeRecipeIDs,
            excludedAllergens: dietPrefs.excludedAllergens.map(\.rawValue).sorted(),
            localDate: localDate,
            localHour: localHour,
            localWeekday: isoWeekday
        )
    }

    /// 只为本轮相关问题提供快照。追问能否补排由服务端结合已授权的对话判断。
    static func needsTodayCalendar(_ prompt: String) -> Bool {
        let text = prompt.lowercased().filter { !$0.isWhitespace }
        func matches(_ pattern: String) -> Bool {
            text.range(of: pattern, options: .regularExpression) != nil
        }
        guard !matches("(别|不要|不用|不许|不想|无需|禁止|不需要|先不|不必|不准).{0,6}(看|查|读|访问|参考|调).{0,8}日历"),
              !matches("系统日历|苹果日历|会议|客户|行程|日历.{0,4}(入口|在哪|哪里|打开|怎么用)|(怎么|如何)(查看|打开|看)日历"),
              !matches("疼|痛|不适|受伤|伤病|平台期|早餐|午餐|晚餐|三餐|饮食|排餐"),
              !matches("明天|明日|昨天|昨日|后天|下周|本周|这周|一周|星期|周[一二三四五六日天]") else {
            return false
        }
        if matches("今天|今日|今晚") {
            return matches("(练|锻炼)[点些]?(什么|啥|哪)|见(什么|哪[个块]?)(部位|肌群|肌肉)")
                || matches("日历|(训练|运动|健身)(安排|计划)|课表|休息日|安排.{0,6}训练")
                || matches("(什么|哪些|啥|有没[有]?|有)(运动|课)(吗|呢|[？?。]|$)")
                || matches("^(我的?)?(今天|今日|今晚)的?(安排|计划)[？?。]?$")
                || (matches("训练|休息") && matches("查|看|什么|有没|有课|是否|是不是|吗|啥|哪些|怎么安排"))
        }
        guard text.contains("日历") else { return false }
        return matches("(怎么|为什么|为何|咋).{0,5}没.{0,6}(调|查|看|读|排|写)")
            || matches("(查|看|调|读|参考).{0,8}日历")
            || (matches("刚才|上面|刚刚|这个|之前|照你说的") && matches("(排|写|放|加|记|补|同步)[进入到上至]"))
    }

    static func localDateString(from date: Date, calendar: Calendar) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        let year = comps.year ?? 1970
        let month = comps.month ?? 1
        let day = comps.day ?? 1
        return String(format: "%04d-%02d-%02d", year, month, day)
    }
}
