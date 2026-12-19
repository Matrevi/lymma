import Foundation
import Testing
import TrainingCore

@Test func trainingAnalyticsEngineBuckets7And90DaysDeduplicatesSourcesAndTracksMuscles() throws {
    let today = "2026-12-19"
    let set1ID = UUID()
    let set2ID = UUID()
    let sets: [ConfirmedSetAnalyticsInput] = [
        // 同 setID 两个修订号：只保留 revision = 2 的 10 次
        ConfirmedSetAnalyticsInput(setID: set1ID, revision: 1, localDate: "2026-12-18", exerciseID: "dumbbell_bench_press", confirmedReps: 8, volumeKgReps: 160),
        ConfirmedSetAnalyticsInput(setID: set1ID, revision: 2, localDate: "2026-12-18", exerciseID: "dumbbell_bench_press", confirmedReps: 10, volumeKgReps: 200),
        // 无负重的徒手动作不贡献负重训练量，但贡献次数与腿部组数
        ConfirmedSetAnalyticsInput(setID: set2ID, revision: 1, localDate: "2026-12-19", exerciseID: "bodyweight-squat", confirmedReps: 15, volumeKgReps: nil)
    ]

    // Watch 与 HealthKit 在 30 秒内记录同一场 30 分钟训练 -> 跨源去重只计一次 30 分钟
    let t0 = Date(timeIntervalSince1970: 1_797_600_000)
    let durations: [WorkoutDurationAnalyticsInput] = [
        WorkoutDurationAnalyticsInput(sourceID: UUID(), startedAt: t0, localDate: "2026-12-18", durationMinutes: 30.0, isFromWatch: true),
        WorkoutDurationAnalyticsInput(sourceID: UUID(), startedAt: t0.addingTimeInterval(25), localDate: "2026-12-18", durationMinutes: 30.5, isFromWatch: false)
    ]

    let bodyMetrics: [DailyBodyMetricInput] = [
        DailyBodyMetricInput(localDate: "2026-12-15", weightKg: 68.4, bodyFatPercent: 18.2),
        DailyBodyMetricInput(localDate: "2026-12-19", weightKg: 68.1, bodyFatPercent: 17.9)
    ]

    // 7 天窗口：按日分桶
    let snap7 = try TrainingAnalyticsEngine.buildTrends(
        todayLocalDate: today,
        windowDays: 7,
        sets: sets,
        durations: durations,
        bodyMetrics: bodyMetrics
    )
    #expect(snap7.journalAvailable)
    #expect(!snap7.hasNoTraining)
    #expect(snap7.points(for: .reps).count == 7)
    #expect(snap7.headlineValue(for: .reps) == 25.0)
    #expect(snap7.headlineValue(for: .days) == 2.0)
    #expect(snap7.headlineValue(for: .volume) == 200.0)
    #expect(snap7.headlineValue(for: .duration) == 30.0)
    #expect(snap7.headlineValue(for: .weight) == 68.1)
    #expect(snap7.headlineValue(for: .fat) == 17.9)
    #expect(snap7.muscleSets.contains { $0.zone == .chest && $0.sets == 1 })
    #expect(snap7.muscleSets.contains { $0.zone == .legs && $0.sets == 1 })

    // 90 天窗口：体重按日（90 点不累加），训练次数按 7 日桶累加（13 桶）
    let snap90 = try TrainingAnalyticsEngine.buildTrends(
        todayLocalDate: today,
        windowDays: 90,
        sets: sets,
        durations: durations,
        bodyMetrics: bodyMetrics
    )
    #expect(snap90.points(for: .weight).count == 90)
    #expect(snap90.headlineValue(for: .weight) == 68.1)
    #expect(snap90.points(for: .reps).count == 13)
    #expect(snap90.headlineValue(for: .reps) == 25.0)

    // 空日记标记 hasNoTraining = true，且缺测指标保持 nil
    let emptySnap = try TrainingAnalyticsEngine.buildTrends(
        todayLocalDate: today,
        windowDays: 7,
        sets: [],
        durations: [],
        bodyMetrics: []
    )
    #expect(emptySnap.hasNoTraining)
    #expect(emptySnap.headlineValue(for: .weight) == nil)
    #expect(emptySnap.headlineValue(for: .reps) == nil)
}

@Test func mochiRoomDispatcherResolvesLightAndActivityDeterministically() {
    let night = MochiRoomDispatcher.resolve(localHour: 23)
    #expect(night.light == .night && night.activity == .sleep)

    let morning = MochiRoomDispatcher.resolve(localHour: 7)
    #expect(morning.light == .day && morning.activity == .stretch)

    let sunsetWeights = MochiRoomDispatcher.resolve(localHour: 18, hasPlannedWorkoutToday: true)
    #expect(sunsetWeights.light == .sunset && sunsetWeights.activity == .weights)

    let sunsetSkip = MochiRoomDispatcher.resolve(localHour: 18, hasPlannedWorkoutToday: true, prefersCardioSkip: true)
    #expect(sunsetSkip.light == .sunset && sunsetSkip.activity == .skip)

    let postWorkout = MochiRoomDispatcher.resolve(localHour: 18, hasPlannedWorkoutToday: true, hasCompletedWorkoutToday: true)
    #expect(postWorkout.activity == .mat)

    let restDayNoon = MochiRoomDispatcher.resolve(localHour: 12, isRestDayToday: true)
    #expect(restDayNoon.activity == .game)
}

@Test func trainingInsightEngineDetectsPlateauProgressingAndWeakMuscleGroups() {
    let today = "2026-12-20"

    // 1. 样本不足返回 insufficientData
    let fewSamples = [
        DailyBodyMetricInput(localDate: "2026-12-18", weightKg: 70.0),
        DailyBodyMetricInput(localDate: "2026-12-20", weightKg: 70.0)
    ]
    let sparse = TrainingInsightEngine.evaluatePlateau(
        todayLocalDate: today,
        bodyMetrics: fewSamples,
        activeTrainingDaysLast14: 4,
        recentDailyIntakeKcal: [],
        dailyCalorieGoal: 1800
    )
    #expect(sparse.status == .insufficientData)
    #expect(sparse.calorieBand == .unknown)

    // 2. 连续 20 天体重横盘且规律训练 -> suspectedPlateau
    let flatMetrics = [
        DailyBodyMetricInput(localDate: "2026-12-01", weightKg: 70.0),
        DailyBodyMetricInput(localDate: "2026-12-05", weightKg: 70.1),
        DailyBodyMetricInput(localDate: "2026-12-10", weightKg: 69.9),
        DailyBodyMetricInput(localDate: "2026-12-15", weightKg: 70.0),
        DailyBodyMetricInput(localDate: "2026-12-20", weightKg: 70.0)
    ]
    let plateau = TrainingInsightEngine.evaluatePlateau(
        todayLocalDate: today,
        bodyMetrics: flatMetrics,
        activeTrainingDaysLast14: 6,
        recentDailyIntakeKcal: [1780, 1810, 1790],
        dailyCalorieGoal: 1800
    )
    #expect(plateau.status == .suspectedPlateau)
    #expect(plateau.calorieBand == .nearMaintenance)
    #expect(!plateau.actionableTips.isEmpty)

    // 3. 体重稳步下降 -> progressing
    let droppingMetrics = [
        DailyBodyMetricInput(localDate: "2026-12-01", weightKg: 71.0),
        DailyBodyMetricInput(localDate: "2026-12-06", weightKg: 70.6),
        DailyBodyMetricInput(localDate: "2026-12-12", weightKg: 70.0),
        DailyBodyMetricInput(localDate: "2026-12-19", weightKg: 69.4)
    ]
    let progressing = TrainingInsightEngine.evaluatePlateau(
        todayLocalDate: today,
        bodyMetrics: droppingMetrics,
        activeTrainingDaysLast14: 5,
        recentDailyIntakeKcal: [1550, 1600, 1580],
        dailyCalorieGoal: 1800
    )
    #expect(progressing.status == .progressing)
    #expect(progressing.calorieBand == .deficit)

    // 4. 薄弱肌群识别（尊重 avoidZones 不误报避开部位）
    let balance = TrainingInsightEngine.evaluateMuscleBalance(
        zoneSets: [.chest: 14, .arms: 10, .shoulders: 8, .abs: 6, .back: 1, .legs: 0],
        avoidZones: [.legs]
    )
    #expect(balance.undertrainedZones == [.back])
    #expect(!balance.undertrainedZones.contains(.legs))
    #expect(balance.dominantZones.contains(.chest))
}
