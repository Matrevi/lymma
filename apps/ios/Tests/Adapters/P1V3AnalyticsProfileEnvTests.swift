import Foundation
import Testing
import TrainingCore
@testable import LymmaPhone

private struct StubWorkoutSource: HealthWorkoutDataSource {
    let workouts: [RawHealthWorkout]
    func isAvailable() -> Bool { true }
    func requestReadAuthorization() async throws(TrainingFailure) {}
    func fetchWorkouts(in interval: DateInterval) async throws(TrainingFailure) -> [RawHealthWorkout] { workouts }
}

private struct StubExtendedHealthSource: HealthExtendedMetricsDataSource {
    let samples: [ExtendedHealthDaySample]
    func isAvailable() -> Bool { true }
    func requestExtendedReadAuthorization() async throws(TrainingFailure) {}
    func fetchDailyMetrics(in interval: DateInterval, timeZone: TimeZone) async throws(TrainingFailure) -> [ExtendedHealthDaySample] { samples }
}

private actor StubWeatherSource: WeatherSnapshotSource {
    var snapshot: LocalWeatherSnapshot?
    var fetchCount = 0

    init(snapshot: LocalWeatherSnapshot?) {
        self.snapshot = snapshot
    }

    func fetchCurrentWeather() async -> LocalWeatherSnapshot? {
        fetchCount += 1
        return snapshot
    }
}

private actor StubHydrationNotificationCenter: HydrationNotificationCenter {
    var granted = true
    var authorizationRequests = 0
    var scheduled: [ScheduledHydrationNotification] = []

    init(granted: Bool = true) {
        self.granted = granted
    }

    func requestAuthorization() async throws(TrainingFailure) -> Bool {
        authorizationRequests += 1
        return granted
    }

    func pendingIdentifiers(withPrefix prefix: String) async -> [String] {
        scheduled.map(\.identifier).filter { $0.hasPrefix(prefix) }
    }

    func removePending(identifiers: [String]) async {
        let removeSet = Set(identifiers)
        scheduled.removeAll { removeSet.contains($0.identifier) }
    }

    func scheduleDaily(_ notification: ScheduledHydrationNotification) async throws(TrainingFailure) {
        scheduled.append(notification)
    }
}

@Test func bodyMetricsStoreAndAnalyticsAdapterMergeManualHealthKitAndJournal() async throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }

    let tz = TimeZone(secondsFromGMT: 8 * 3600)!
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = tz
    let today = cal.date(from: DateComponents(year: 2026, month: 12, day: 19, hour: 18, minute: 0))!
    let todayKey = "2026-12-19"

    let journal = LocalJournal(folder: root.appending(path: "Journal"), now: { today })
    let watchStore = WatchSessionStore(folder: root.appending(path: "WatchSessions"), now: { today })
    let bodyStore = LocalBodyMetricsStore(folder: root.appending(path: "BodyMetrics"), now: { today })
    let planStore = LocalPlanStore(folder: root.appending(path: "Plans"))
    let nutritionStore = LocalNutritionStore(folder: root.appending(path: "Nutrition"))
    let profileStore = LocalProfileStore(folder: root.appending(path: "Profile"))

    let hkWorkout = RawHealthWorkout(systemID: UUID(), startedAt: today.addingTimeInterval(-3600), durationSeconds: 1800)
    let hkExt = ExtendedHealthDaySample(
        localDate: todayKey,
        activeEnergyKcal: 420,
        weightKg: 69.0,
        bodyFatPercent: 18.5,
        restingHeartRateBPM: 58,
        hrvSDNNMs: 62,
        sleepMinutes: 450,
        steps: 8200
    )
    let health = HealthKitHistory(
        source: StubWorkoutSource(workouts: [hkWorkout]),
        extendedSource: StubExtendedHealthSource(samples: [hkExt])
    )

    // 记 1 组卧推并保存负重详情（双手各 10 kg × 10 次 = 200 kg·次）
    let draft = historicalSetDraft("dumbbell_bench_press", at: today)
    let saved = try await journal.confirm(draft, reps: 10, expectedRevision: 0)
    try await journal.saveSetDetail(SetDetailRecord(
        setID: saved.draft.setID,
        loadValue: 10.0,
        loadUnit: .kg,
        loadScope: .perHandBothArms,
        workingSide: .bilateral,
        rpe: 8,
        restSeconds: 60,
        evaluatedReps: 10,
        cleanReps: 9
    ))

    // 手工修改今日体重 68.5（优先于 HealthKit 69.0），未手填消耗时回退 HealthKit 420 大卡
    _ = try await bodyStore.saveWeight(68.5, for: todayKey)

    let analytics: any PhoneTrainingAnalytics = TrainingAnalyticsAdapter(
        journal: journal,
        watchStore: watchStore,
        healthHistory: health,
        bodyMetricsStore: bodyStore,
        nutritionStore: nutritionStore,
        planStore: planStore,
        profileStore: profileStore
    )

    let energyFromHK = try await analytics.todayEnergy(for: today, timeZone: tz)
    #expect(energyFromHK.activeEnergyKcal == 420)
    #expect(energyFromHK.source == .healthKit)

    // 手填 0 大卡严格记录为 0（而非 nil）
    _ = try await bodyStore.saveActiveEnergyKcal(0, for: todayKey)
    let energyManualZero = try await analytics.todayEnergy(for: today, timeZone: tz)
    #expect(energyManualZero.activeEnergyKcal == 0)
    #expect(energyManualZero.source == .manual)

    let trends7 = try await analytics.trends(today: today, windowDays: 7, timeZone: tz)
    #expect(trends7.headlineValue(for: .weight) == 68.5)
    #expect(trends7.headlineValue(for: .fat) == 18.5)
    #expect(trends7.headlineValue(for: .volume) == 200.0)
    #expect(trends7.headlineValue(for: .duration) == 30.0)
    #expect(trends7.headlineValue(for: .reps) == 10.0)
    #expect(trends7.muscleSets.first?.zone == .chest)

    let bodySnap = try await analytics.bodySnapshot(for: today, isDayFinished: false, restingEnergyEstimateKcal: 1500, timeZone: tz)
    #expect(bodySnap.weightKg == 68.5)
    #expect(bodySnap.steps == 8200)
    #expect(bodySnap.muscleZoneSets48h[.chest] == 1)

    let mochi = try await analytics.mochiRoomMoment(for: today, timeZone: tz)
    #expect(mochi.light == .sunset)
    #expect(mochi.activity == .mat) // 已完成训练进入恢复待机
}

@Test func watchAnalyticsExcludePausesAndMirroredJournalTime() async throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let today = Date(timeIntervalSince1970: 1_797_739_200)
    let zone = try #require(TimeZone(secondsFromGMT: 8 * 3600))
    let journal = LocalJournal(folder: root.appending(path: "Journal"), now: { today })
    let store = WatchSessionStore(folder: root.appending(path: "Sessions"), now: { today })
    let analytics = TrainingAnalyticsAdapter(
        journal: journal, watchStore: store,
        healthHistory: HealthKitHistory(source: StubWorkoutSource(workouts: []),
                                       extendedSource: StubExtendedHealthSource(samples: [])),
        bodyMetricsStore: LocalBodyMetricsStore(folder: root.appending(path: "Body"), now: { today }),
        nutritionStore: LocalNutritionStore(folder: root.appending(path: "Nutrition")),
        planStore: LocalPlanStore(folder: root.appending(path: "Plans")),
        profileStore: LocalProfileStore(folder: root.appending(path: "Profile"))
    )
    // 旧日记镜像 10 分钟，新文件扣除暂停后仅 2 分钟。另一次力量训练 1 分钟。
    let run = WatchSessionMeta(startDate: today.addingTimeInterval(-600), endDate: today, sampleRate: 0,
                               sampleCount: 0, activityName: "跑步", distanceMeters: 300, kind: .route,
                               activeDuration: 120)
    var old = run
    old.activeDuration = nil
    _ = try await store.saveEndSummary(meta: old, samples: [], points: [], journal: journal)
    _ = try await store.saveEndSummary(meta: run, samples: [], points: [], journal: nil)
    let strength = WatchSessionMeta(startDate: today.addingTimeInterval(-1_800),
                                    endDate: today.addingTimeInterval(-900), sampleRate: 15,
                                    sampleCount: 0, activityName: "力量训练", liveRepCount: 25,
                                    kind: .motion, activeDuration: 60, setCount: 3)
    _ = try await store.saveEndSummary(meta: strength, samples: [], points: [], journal: journal)
    let trends = try await analytics.trends(today: today, windowDays: 7, timeZone: zone)
    #expect(trends.headlineValue(for: .duration) == 3)
    #expect(trends.muscleSets.isEmpty)
    let avatar = try await analytics.avatarEnhancement(for: today, timeZone: zone)
    #expect(avatar.watchActiveMinutesToday == 3 && avatar.watchBoostXP7d == 0)
    let body = try await analytics.bodySnapshot(for: today, timeZone: zone)
    #expect(body.effectiveTrainingDaysLast7 == 0)
}

@Test func localProfileStoreAndAchievementDashboardProjectCompleteV3State() async throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }

    let profileStore: any PhoneProfileStore = LocalProfileStore(folder: root.appending(path: "Profile"))
    let updated = try await profileStore.setNickname("  超级健身达人测试昵称超出十六字符截断  ")
    #expect(updated.nickname.count == PhoneProfileRecord.maxNicknameLength)
    _ = try await profileStore.setSignature("清晨跑步，周末力量。")
    _ = try await profileStore.setOutfit("日光黄")
    _ = try await profileStore.setSelectedAvatar("08")

    let fakeAvatar = Data([0xFF, 0xD8, 0xFF, 0xD9])
    try await profileStore.replaceImage(.avatar, data: fakeAvatar)
    #expect(try await profileStore.loadImageData(.avatar) == fakeAvatar)
    #expect(try await profileStore.profile().hasAvatarImage)

    let growth = try await profileStore.recordGrowthEvent(
        GrowthXPEvent(sourceKey: "set-1", localDate: "2026-12-19", kind: .confirmedSet, bonusQualified: true),
        currentLocalDate: "2026-12-19"
    )
    #expect(growth.effectiveXP == 35)
    #expect(growth.hasFirstSetHeadband)

    // 成就进度投影：单次 600s 训练 + 120 次徒手深蹲 -> 解锁 badge-01，badge-08 进度 120/300 次，badge-12 双进度
    let achStore: any PhoneAchievementStore = LocalAchievementStore(folder: root.appending(path: "Achievements"))
    let dashboard = try await achStore.dashboardSnapshot(
        accountID: "local",
        workouts: [AchievementWorkoutSample(sourceID: UUID(), performedAt: .now, durationSeconds: 600)],
        exercises: [AchievementExerciseSample(sourceID: UUID(), performedAt: .now, exerciseID: "bodyweight-squat", reps: 120)],
        timeZone: .current
    )
    #expect(dashboard.items.count == 13)
    #expect(dashboard.unlocked.contains(.badge01))
    #expect(dashboard.featured == [.badge01])
    let squatBadge = try #require(dashboard.items.first { $0.id == .badge08 })
    #expect(squatBadge.progressItems == [AchievementMetricProgressItem(value: 120, goal: 300, unit: "次")])
    let hexBadge = try #require(dashboard.items.first { $0.id == .badge12 })
    #expect(hexBadge.progressItems.count == 2)
    #expect(hexBadge.progressItems[1].unit == "种动作")
}

@Test func weatherAdapterCachesAndRespectsDisableFlagAndHydrationSchedulerManagesPermissions() async throws {
    let fixedNow = Date(timeIntervalSince1970: 1_797_600_000)
    let weatherSource = StubWeatherSource(
        snapshot: LocalWeatherSnapshot(temperatureCelsius: 19, sky: .sunny, fetchedAt: fixedNow)
    )
    let weather = WeatherAdapter(source: weatherSource, cacheTTLSeconds: 1800, now: { fixedNow })

    // 关闭天气开关直接返回 nil 且不触发上游请求
    #expect(await weather.currentWeather(enabled: false) == nil)
    #expect(await weatherSource.fetchCount == 0)

    // 开启后拉取一次并命中缓存
    let first = await weather.currentWeather(enabled: true)
    let second = await weather.currentWeather(enabled: true)
    #expect(first?.temperatureCelsius == 19 && first?.sky == .sunny)
    #expect(second == first)
    #expect(await weatherSource.fetchCount == 1)

    // 饮水提醒调度：空计划不申请权限；非空计划精确注册 3 条；权限拒绝抛 .denied
    let center = StubHydrationNotificationCenter(granted: true)
    let scheduler = HydrationReminderScheduler(center: center)
    try await scheduler.syncReminders(for: nil)
    #expect(await center.authorizationRequests == 0)

    let plan = try #require(HydrationPlanRecord(goalMilliliters: 2000, reminderMinutes: [540, 720, 960]))
    try await scheduler.syncReminders(for: plan)
    #expect(await center.authorizationRequests == 1)
    #expect(await center.scheduled.count == 3)
    #expect(await center.scheduled.map(\.identifier) == ["lymma.hydration.540", "lymma.hydration.720", "lymma.hydration.960"])

    let deniedScheduler = HydrationReminderScheduler(center: StubHydrationNotificationCenter(granted: false))
    await #expect(throws: TrainingFailure.denied) {
        try await deniedScheduler.syncReminders(for: plan)
    }
}
