import Foundation
import Testing
import TrainingCore

private func utcDate(_ year: Int, _ month: Int, _ day: Int, hour: Int = 10) -> Date {
    var comps = DateComponents()
    comps.calendar = Calendar(identifier: .gregorian)
    comps.timeZone = TimeZone(secondsFromGMT: 0)
    comps.year = year
    comps.month = month
    comps.day = day
    comps.hour = hour
    return comps.date!
}

@Test func achievementThresholdsRespectExactBoundariesAndDeduplicateBySourceID() {
    let utc = TimeZone(secondsFromGMT: 0)!
    let day = utcDate(2026, 12, 18)

    // 边界前 1 单位：全部不应解锁
    let duplicateWorkoutID = UUID()
    let duplicateSquatID = UUID()
    let below = AchievementEngine.evaluate(
        workouts: [
            AchievementWorkoutSample(sourceID: duplicateWorkoutID, performedAt: day, durationSeconds: 299),
            // 同一 sourceID 重复同步不应叠加为 598 秒
            AchievementWorkoutSample(sourceID: duplicateWorkoutID, performedAt: day, durationSeconds: 299)
        ],
        exercises: [
            AchievementExerciseSample(sourceID: UUID(), performedAt: day, exerciseID: "jumping_jack", reps: 299),
            AchievementExerciseSample(sourceID: UUID(), performedAt: day, exerciseID: "dumbbell_shoulder_press", reps: 149),
            AchievementExerciseSample(sourceID: UUID(), performedAt: day, exerciseID: "plank", durationSeconds: 599),
            AchievementExerciseSample(sourceID: UUID(), performedAt: day, exerciseID: "dumbbell_bicep_curl", reps: 199),
            AchievementExerciseSample(sourceID: UUID(), performedAt: day, exerciseID: "jump_rope", reps: 999),
            AchievementExerciseSample(sourceID: duplicateSquatID, performedAt: day, exerciseID: "bodyweight-squat", reps: 299),
            // 同 ID 重复提交不双倍计次
            AchievementExerciseSample(sourceID: duplicateSquatID, performedAt: day, exerciseID: "bodyweight-squat", reps: 299),
            AchievementExerciseSample(sourceID: UUID(), performedAt: day, exerciseID: "outdoor_running", distanceMeters: 19_999),
            AchievementExerciseSample(sourceID: UUID(), performedAt: day, exerciseID: "burpee", reps: 99)
        ],
        timeZone: utc
    )
    #expect(below.unlocked.isEmpty)
    #expect(below.effectiveTrainingDays == 0)

    // 刚好达到阈值：01、03–10 全部解锁
    let exact = AchievementEngine.evaluate(
        workouts: [
            AchievementWorkoutSample(sourceID: UUID(), performedAt: day, durationSeconds: 300)
        ],
        exercises: [
            AchievementExerciseSample(sourceID: UUID(), performedAt: day, exerciseID: "jumping_jack", reps: 300),
            AchievementExerciseSample(sourceID: UUID(), performedAt: day, exerciseID: "dumbbell_shoulder_press", reps: 150),
            AchievementExerciseSample(sourceID: UUID(), performedAt: day, exerciseID: "plank", durationSeconds: 600),
            AchievementExerciseSample(sourceID: UUID(), performedAt: day, exerciseID: "dumbbell_bicep_curl", reps: 200),
            AchievementExerciseSample(sourceID: UUID(), performedAt: day, exerciseID: "jump_rope", reps: 1_000),
            AchievementExerciseSample(sourceID: UUID(), performedAt: day, exerciseID: "bodyweight-squat", reps: 300),
            AchievementExerciseSample(sourceID: UUID(), performedAt: day, exerciseID: "outdoor_running", distanceMeters: 20_000),
            AchievementExerciseSample(sourceID: UUID(), performedAt: day, exerciseID: "burpee", reps: 100)
        ],
        timeZone: utc
    )
    let expected: Set<AchievementID> = [
        .badge01, .badge03, .badge04, .badge05, .badge06, .badge07, .badge08, .badge09, .badge10
    ]
    #expect(exact.unlocked == expected)
    #expect(!exact.unlocked.contains(.badge13))
}

@Test func rolling7DaysAndFourConsecutiveNaturalWeeksAcrossYearBoundary() {
    let utc = TimeZone(secondsFromGMT: 0)!

    // 滚动 7 天窗口边界：Day 1、Day 4、Day 8（跨度 8 天）不解锁 badge-02
    let spreadOut = AchievementEngine.evaluate(
        workouts: [
            AchievementWorkoutSample(sourceID: UUID(), performedAt: utcDate(2026, 12, 1), durationSeconds: 300),
            AchievementWorkoutSample(sourceID: UUID(), performedAt: utcDate(2026, 12, 4), durationSeconds: 300),
            AchievementWorkoutSample(sourceID: UUID(), performedAt: utcDate(2026, 12, 8), durationSeconds: 300)
        ],
        exercises: [],
        timeZone: utc
    )
    #expect(!spreadOut.unlocked.contains(.badge02))

    // 同日两段 150 秒合计 300 秒计 1 个有效训练日（不触发需单次 5 分钟的 badge-01）
    let splitDay = AchievementEngine.evaluate(
        workouts: [
            AchievementWorkoutSample(sourceID: UUID(), performedAt: utcDate(2026, 12, 1, hour: 8), durationSeconds: 150),
            AchievementWorkoutSample(sourceID: UUID(), performedAt: utcDate(2026, 12, 1, hour: 19), durationSeconds: 150),
            AchievementWorkoutSample(sourceID: UUID(), performedAt: utcDate(2026, 12, 4), durationSeconds: 150),
            AchievementWorkoutSample(sourceID: UUID(), performedAt: utcDate(2026, 12, 4, hour: 18), durationSeconds: 150),
            AchievementWorkoutSample(sourceID: UUID(), performedAt: utcDate(2026, 12, 7), durationSeconds: 150),
            AchievementWorkoutSample(sourceID: UUID(), performedAt: utcDate(2026, 12, 7, hour: 18), durationSeconds: 150)
        ],
        exercises: [],
        timeZone: utc
    )
    #expect(!splitDay.unlocked.contains(.badge01))
    #expect(splitDay.unlocked.contains(.badge02))
    #expect(splitDay.effectiveTrainingDays == 3)

    // 跨年连续 4 个自然周（周一至周日），每周 3 个有效训练日：
    // 2026-12-14 (周一), 2026-12-21 (周一), 2026-12-28 (周一，跨 2027-01-01), 2027-01-04 (周一)
    let weekStarts = [
        utcDate(2026, 12, 14),
        utcDate(2026, 12, 21),
        utcDate(2026, 12, 28),
        utcDate(2027, 1, 4)
    ]
    var workouts: [AchievementWorkoutSample] = []
    for monday in weekStarts {
        for offset in [0, 2, 5] {
            workouts.append(AchievementWorkoutSample(
                sourceID: UUID(),
                performedAt: monday.addingTimeInterval(TimeInterval(offset * 86_400)),
                durationSeconds: 300
            ))
        }
    }
    let fourWeeks = AchievementEngine.evaluate(workouts: workouts, exercises: [], timeZone: utc)
    #expect(fourWeeks.unlocked.contains(.badge11))
}

@Test func badge12RequiresBoth30DaysAnd5ExercisesAndAll12UnlockMochiBadge13Permanently() {
    let utc = TimeZone(secondsFromGMT: 0)!
    let base = utcDate(2026, 11, 1)

    let thirtyDayWorkouts = (0..<30).map { offset in
        AchievementWorkoutSample(
            sourceID: UUID(),
            performedAt: base.addingTimeInterval(TimeInterval(offset * 86_400)),
            durationSeconds: 300
        )
    }

    // 30 天但只有 4 种动作：不解锁 badge-12
    let fourKinds = ["bodyweight-squat", "jumping_jack", "burpee", "dumbbell_bicep_curl"].map { id in
        AchievementExerciseSample(sourceID: UUID(), performedAt: base, exerciseID: id, reps: 10)
    }
    let missingKind = AchievementEngine.evaluate(workouts: thirtyDayWorkouts, exercises: fourKinds, timeZone: utc)
    #expect(!missingKind.unlocked.contains(.badge12))
    #expect(missingKind.effectiveTrainingDays == 30)
    #expect(missingKind.distinctExerciseCount == 4)

    // 补足第 5 种动作 + 已有前 11 枚普通徽章：解锁 badge-12 并同步解锁隐藏 EX badge-13
    let fiveKinds = fourKinds + [
        AchievementExerciseSample(sourceID: UUID(), performedAt: base, exerciseID: "plank", durationSeconds: 60)
    ]
    let elevenOrdinary = Set(AchievementID.ordinary.filter { $0 != .badge12 })
    let completed = AchievementEngine.evaluate(
        workouts: thirtyDayWorkouts,
        exercises: fiveKinds,
        existingUnlocked: elevenOrdinary,
        timeZone: utc
    )
    #expect(completed.unlocked.contains(.badge12))
    #expect(completed.unlocked.contains(.badge13))
    #expect(completed.newlyUnlocked == [.badge12, .badge13])

    // 永久保留规则：后续空数据评估不会回收已获得的徽章，且不再报告为新解锁
    let retained = AchievementEngine.evaluate(
        workouts: [],
        exercises: [],
        existingUnlocked: completed.unlocked,
        timeZone: utc
    )
    #expect(retained.unlocked == completed.unlocked)
    #expect(retained.newlyUnlocked.isEmpty)
}
