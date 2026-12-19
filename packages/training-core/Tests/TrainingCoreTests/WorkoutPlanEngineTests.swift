import Foundation
import Testing
import TrainingCore

@Test func generatesDeterministicWeeklySplitsWithRestDaysAndAvoidZones() {
    let profile3 = TrainingProfile(goal: .muscleGain, daysPerWeek: 3, experience: .beginner, equipmentEnvironment: .dumbbellHome)
    let plan3 = WorkoutPlanEngine.generateWeeklyPlan(profile: profile3)
    #expect(plan3.days.count == 7)
    #expect(plan3.days.filter { !$0.isRestDay }.count == 3)
    #expect(plan3.days.filter { $0.isRestDay }.count == 4)

    let profile5 = TrainingProfile(
        goal: .fatLoss,
        daysPerWeek: 5,
        experience: .intermediate,
        equipmentEnvironment: .dumbbellHome,
        avoidZones: [.shoulders]
    )
    let plan5 = WorkoutPlanEngine.generateWeeklyPlan(profile: profile5)
    #expect(plan5.days.filter { !$0.isRestDay }.count == 5)
    for day in plan5.days {
        for item in day.items {
            #expect(ExerciseCatalog.definition(for: item.exerciseID)?.primaryZone != .shoulders)
        }
    }
}

@Test func tier1AdvisorDetectsPushPullImbalanceOrderVolume48hConflictAndRejectsHallucinations() throws {
    // 单日计划含 3 个推类且弯举排在卧推前，同时总组数 > 16（新手上限）
    let items = [
        PlanExerciseItem(exerciseID: "dumbbell_bicep_curl", targetSets: 4),
        PlanExerciseItem(exerciseID: "dumbbell_bench_press", targetSets: 5),
        PlanExerciseItem(exerciseID: "dumbbell_shoulder_press", targetSets: 4),
        PlanExerciseItem(exerciseID: "dumbbell_lateral_raise", targetSets: 4)
    ]
    let suggestions = PlanAdvisorEngine.inspect(
        items: items,
        weekday: .wednesday,
        profile: TrainingProfile(experience: .beginner),
        highLoadZones48h: [.chest]
    )
    let kinds = Set(suggestions.map(\.kind))
    #expect(kinds.contains(.pushPullImbalance))
    #expect(kinds.contains(.dailyVolumeWarning))
    #expect(kinds.contains(.compoundOrderOptimization))
    #expect(kinds.contains(.recentMuscleLoadConflict))

    // 应用智能排序建议后，复合动作（卧推/肩推）排在孤立动作（弯举/侧平举）前
    let orderSuggestion = try #require(suggestions.first { $0.kind == .compoundOrderOptimization })
    let plan = WeeklyPlan(days: [DayPlan(weekday: .wednesday, title: "上肢训练", status: .pending, items: items)])
    let sorted = try WorkoutPlanEngine.apply(orderSuggestion.operations, to: plan)
    #expect(sorted.days.first?.items.first?.exerciseID == "dumbbell_bench_press")

    // 强校验门禁拦截不存在于本地目录的幻觉动作
    #expect(throws: TrainingFailure.invalidInput) {
        try WorkoutPlanEngine.validate([
            .add(weekday: .monday, item: PlanExerciseItem(exerciseID: "hallucinated_fly_999"))
        ])
    }
}

@Test func adaptiveProgressionSuggestsDoubleProgressionOrDeloadWithoutSilentWrites() {
    let progressed = AdaptiveProgressionEngine.suggestAdjustments(performances: [
        ExercisePerformanceSummary(
            exerciseID: "dumbbell_bench_press",
            weekday: .monday,
            consecutiveTargetMetSessions: 2,
            recentCompletionRate: 1.0,
            cleanRepRatio: 0.85,
            userReportedDiscomfort: false,
            currentTargetSets: 3,
            currentLoadKg: 10.0
        )
    ])
    #expect(progressed.count == 1)
    #expect(progressed[0].kind == .doubleProgression)

    // 勾选不适或无纠错率 < 60%：立刻停进阶并输出减量/恢复日建议
    let deload = AdaptiveProgressionEngine.suggestAdjustments(performances: [
        ExercisePerformanceSummary(
            exerciseID: "dumbbell_bench_press",
            weekday: .monday,
            consecutiveTargetMetSessions: 3,
            recentCompletionRate: 1.0,
            cleanRepRatio: 0.50,
            userReportedDiscomfort: true,
            currentTargetSets: 3,
            currentLoadKg: 10.0
        )
    ])
    #expect(deload.count == 1)
    #expect(deload[0].kind == .deloadProtection)
}

@Test func calendarDayPlanValidationAndWeeklyProposalMatchV3Rules() throws {
    #expect(CalendarDayPlan.isValidLocalDateKey("2026-12-20"))
    #expect(!CalendarDayPlan.isValidLocalDateKey("2026-02-30"))
    #expect(!CalendarDayPlan.isValidLocalDateKey("2026/12/20"))

    let goals3 = TrainingGoalsRecord(
        dailyActiveKcalGoal: 600,
        weeklyDaysGoal: 3,
        splitCycle: [.chestAndShoulders, .backAndArms, .legs],
        cycleStartDate: "2026-12-14"
    )
    #expect(goals3.isValid)
    #expect(goals3.split == .three)

    let invalidGoals = TrainingGoalsRecord(
        dailyActiveKcalGoal: 0,
        weeklyDaysGoal: 3,
        splitCycle: [.legs, .legs, .backAndArms]
    )
    #expect(!invalidGoals.isValid)

    let week = [
        "2026-12-14", "2026-12-15", "2026-12-16",
        "2026-12-17", "2026-12-18", "2026-12-19", "2026-12-20"
    ]
    let proposal = try WorkoutPlanEngine.proposeCalendarWeek(weekDates: week, goals: goals3, startingFocus: .backAndArms)
    #expect(proposal.count == 7)
    #expect(proposal.filter { !$0.isRestDay }.count == 3)
    #expect(proposal.first(where: { !$0.isRestDay })?.title == "背臂训练")

    // 规范化将上游 Pushups 归一为 push_up，且拦截重复动作
    let clean = CalendarDayPlan(
        localDate: "2026-12-20",
        title: " 胸部训练 ",
        items: [PlanExerciseItem(exerciseID: "Pushups", targetSets: 4, targetRepsMin: 10, targetRepsMax: 12)]
    ).normalized()
    #expect(clean?.title == "胸部训练")
    #expect(clean?.items.first?.exerciseID == "push_up")

    let duplicateItems = CalendarDayPlan(
        localDate: "2026-12-20",
        items: [
            PlanExerciseItem(exerciseID: "push_up", targetSets: 3),
            PlanExerciseItem(exerciseID: "Pushups", targetSets: 3)
        ]
    ).normalized()
    #expect(duplicateItems == nil)
}
