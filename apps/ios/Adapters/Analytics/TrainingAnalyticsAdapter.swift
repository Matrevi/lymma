import Foundation
import TrainingCore

/// 跨源运动趋势、首页能量、六维身体快照与墨驰小屋场景聚合适配器（P1-2 & P1-4）。
/// 融合 `LocalJournal`、`WatchSessionStore`、`HealthKitHistory`、`LocalBodyMetricsStore`、
/// `LocalNutritionStore`、`LocalPlanStore` 与 `LocalProfileStore`，任一可选外部源（如 HealthKit）不可用时优雅降级不阻断主页面。
actor TrainingAnalyticsAdapter: PhoneTrainingAnalytics {
    private let journal: LocalJournal
    private let watchStore: WatchSessionStore
    private let healthHistory: HealthKitHistory
    private let bodyMetricsStore: LocalBodyMetricsStore
    private let nutritionStore: LocalNutritionStore
    private let planStore: LocalPlanStore
    private let profileStore: LocalProfileStore

    init(
        journal: LocalJournal,
        watchStore: WatchSessionStore,
        healthHistory: HealthKitHistory,
        bodyMetricsStore: LocalBodyMetricsStore,
        nutritionStore: LocalNutritionStore,
        planStore: LocalPlanStore,
        profileStore: LocalProfileStore
    ) {
        self.journal = journal
        self.watchStore = watchStore
        self.healthHistory = healthHistory
        self.bodyMetricsStore = bodyMetricsStore
        self.nutritionStore = nutritionStore
        self.planStore = planStore
        self.profileStore = profileStore
    }

    func trends(
        today: Date = .now,
        windowDays: Int = 7,
        timeZone: TimeZone = .current
    ) async throws(TrainingFailure) -> TrainingTrendsSnapshot {
        guard TrainingAnalyticsEngine.supportedWindows.contains(windowDays) else {
            throw .invalidInput
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let todayKey = Self.localDateKey(for: today, calendar: calendar)
        let interval = Self.windowInterval(endingOn: today, days: windowDays, calendar: calendar)

        // 1. 手机日记组记录与负重详情（读取失败时标记 journalAvailable = false，不崩溃）
        let setInputs: [ConfirmedSetAnalyticsInput]?
        var journalDurations: [WorkoutDurationAnalyticsInput] = []
        do {
            let savedSets = try await journal.sets(in: interval)
            var mapped: [ConfirmedSetAnalyticsInput] = []
            mapped.reserveCapacity(savedSets.count)
            for item in savedSets {
                let detail = try? await journal.setDetail(for: item.draft.setID)
                let volume = detail?.volumeKgReps(confirmedReps: item.confirmedReps)
                mapped.append(ConfirmedSetAnalyticsInput(
                    setID: item.draft.setID,
                    revision: item.revision,
                    localDate: Self.localDateKey(for: item.draft.finishedAt, calendar: calendar),
                    exerciseID: item.draft.exerciseID,
                    confirmedReps: item.confirmedReps,
                    volumeKgReps: volume
                ))
            }
            let activities = try await journal.activityRecords(in: interval)
            setInputs = mapped
            for rec in activities {
                if let sec = rec.durationSeconds, sec > 0 {
                    journalDurations.append(WorkoutDurationAnalyticsInput(
                        sourceID: rec.id,
                        startedAt: rec.finishedAt.addingTimeInterval(-Double(sec)),
                        localDate: Self.localDateKey(for: rec.finishedAt, calendar: calendar),
                        durationMinutes: Double(sec) / 60.0,
                        isFromWatch: false
                    ))
                }
            }
        } catch {
            setInputs = nil
        }

        // 2. 合并 Watch 训练时长与 HealthKit 训练时长（跨源由 TrainingAnalyticsEngine 去重）
        var durationInputs = journalDurations
        if let watchSessions = try? await watchStore.listSummaries() {
            // 跑步日记以手表场次 ID 写入。优先手表最终有效时长，避免旧镜像较长或跨日时重复入账。
            let mirrored = Set(watchSessions.filter { $0.meta.resolvedKind == .route }.map(\.id))
            durationInputs.removeAll { mirrored.contains($0.sourceID) }
            for session in watchSessions where !session.meta.isDemo && interval.contains(session.meta.startDate) {
                let minutes = session.meta.trainingDuration / 60.0
                if minutes > 0 {
                    durationInputs.append(WorkoutDurationAnalyticsInput(
                        sourceID: session.id,
                        startedAt: session.meta.startDate,
                        localDate: Self.localDateKey(for: session.meta.startDate, calendar: calendar),
                        durationMinutes: minutes,
                        isFromWatch: true
                    ))
                }
            }
        }
        if let hkWorkouts = try? await healthHistory.workouts(in: interval) {
            for workout in hkWorkouts {
                let minutes = workout.durationSeconds / 60.0
                if minutes > 0 {
                    durationInputs.append(WorkoutDurationAnalyticsInput(
                        sourceID: Self.stableWorkoutID(startedAt: workout.startedAt, duration: workout.durationSeconds),
                        startedAt: workout.startedAt,
                        localDate: Self.localDateKey(for: workout.startedAt, calendar: calendar),
                        durationMinutes: minutes,
                        isFromWatch: false
                    ))
                }
            }
        }

        // 3. 合并 HealthKit 与手工体征（同日手工字段优先）
        let mergedBody = await mergedBodyMetrics(in: interval, timeZone: timeZone)

        return try TrainingAnalyticsEngine.buildTrends(
            todayLocalDate: todayKey,
            windowDays: windowDays,
            sets: setInputs,
            durations: durationInputs,
            bodyMetrics: mergedBody
        )
    }

    func todayEnergy(
        for date: Date = .now,
        timeZone: TimeZone = .current
    ) async throws(TrainingFailure) -> DailyEnergyReadingSnapshot {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let dayKey = Self.localDateKey(for: date, calendar: calendar)

        if let manual = try await bodyMetricsStore.record(for: dayKey),
           let kcal = manual.activeEnergyKcal {
            return DailyEnergyReadingSnapshot(localDate: dayKey, activeEnergyKcal: kcal, source: .manual)
        }

        let dayInterval = Self.windowInterval(endingOn: date, days: 1, calendar: calendar)
        if let hkDays = try? await healthHistory.dailyExtendedMetrics(in: dayInterval, timeZone: timeZone),
           let hkToday = hkDays.first(where: { $0.localDate == dayKey }),
           let kcal = hkToday.activeEnergyKcal {
            return DailyEnergyReadingSnapshot(localDate: dayKey, activeEnergyKcal: kcal, source: .healthKit)
        }

        return DailyEnergyReadingSnapshot(localDate: dayKey, activeEnergyKcal: nil, source: nil)
    }

    func bodySnapshot(
        for date: Date = .now,
        isDayFinished: Bool = false,
        restingEnergyEstimateKcal: Double? = nil,
        timeZone: TimeZone = .current
    ) async throws(TrainingFailure) -> BodySnapshot {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let dayKey = Self.localDateKey(for: date, calendar: calendar)
        let dayInterval = Self.windowInterval(endingOn: date, days: 1, calendar: calendar)
        let last48h = DateInterval(start: date.addingTimeInterval(-48 * 3600), end: date.addingTimeInterval(1))
        let last7d = Self.windowInterval(endingOn: date, days: 7, calendar: calendar)

        let nutrition = try? await nutritionStore.optionalDailySummary(for: dayKey)
        let planProfile = try? await planStore.profile()
        let energy = try await todayEnergy(for: date, timeZone: timeZone)

        let recent48hSets = (try? await journal.sets(in: last48h)) ?? []
        let recent7dSets = (try? await journal.sets(in: last7d)) ?? []
        var activeDays7 = Set(recent7dSets.map { Self.localDateKey(for: $0.draft.finishedAt, calendar: calendar) })
        if let watchSessions = try? await watchStore.listSummaries() {
            for s in watchSessions where !s.meta.isDemo && last7d.contains(s.meta.startDate) && s.meta.trainingDuration >= 300 {
                activeDays7.insert(Self.localDateKey(for: s.meta.startDate, calendar: calendar))
            }
        }

        let hkToday = (try? await healthHistory.dailyExtendedMetrics(in: dayInterval, timeZone: timeZone))?
            .first(where: { $0.localDate == dayKey })
        let manualToday = try? await bodyMetricsStore.record(for: dayKey)
        let growth = (try? await profileStore.growthSnapshot(currentLocalDate: dayKey))
            ?? AvatarGrowthEngine.evaluate(events: [], currentLocalDate: dayKey)

        let input = BodySnapshotInput(
            localDate: dayKey,
            isDayFinished: isDayFinished,
            confirmedIntakeKcal: (nutrition?.confirmedMealCount ?? 0) > 0 ? nutrition?.totalKcal : nil,
            fullDayActiveEnergyKcal: energy.activeEnergyKcal,
            restingEnergyEstimateKcal: restingEnergyEstimateKcal,
            proteinGrams: (nutrition?.confirmedMealCount ?? 0) > 0 ? nutrition?.totalProteinGrams : nil,
            proteinTargetGrams: planProfile?.dailyProteinTargetGrams,
            waterMilliliters: (nutrition?.totalWaterMilliliters ?? 0) > 0 ? nutrition?.totalWaterMilliliters : nil,
            confirmedExerciseIDsLast48h: recent48hSets.map(\.draft.exerciseID),
            restingHeartRateBPM: hkToday?.restingHeartRateBPM,
            hrvSDNNMs: hkToday?.hrvSDNNMs,
            sleepMinutes: hkToday?.sleepMinutes,
            steps: hkToday?.steps,
            effectiveTrainingDaysLast7: activeDays7.count,
            weightKg: manualToday?.weightKg ?? hkToday?.weightKg,
            bodyFatPercent: manualToday?.bodyFatPercent ?? hkToday?.bodyFatPercent,
            growth: growth
        )
        return BodyModelEngine.computeSnapshot(from: input)
    }

    func mochiRoomMoment(
        for date: Date = .now,
        timeZone: TimeZone = .current
    ) async throws(TrainingFailure) -> MochiRoomMomentDecision {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let dayKey = Self.localDateKey(for: date, calendar: calendar)
        let hour = calendar.component(.hour, from: date)
        let dayInterval = Self.windowInterval(endingOn: date, days: 1, calendar: calendar)

        let snapshot = try? await bodySnapshot(for: date, isDayFinished: false, restingEnergyEstimateKcal: nil, timeZone: timeZone)
        let calendarPlan = try? await planStore.calendarPlan(for: dayKey)
        let todaySets = (try? await journal.sets(in: dayInterval)) ?? []
        let watchToday = ((try? await watchStore.listSummaries()) ?? []).filter { dayInterval.contains($0.meta.startDate) }

        let hasCompletedToday = !todaySets.isEmpty || !watchToday.isEmpty
        let isRestDay = calendarPlan?.isRestDay ?? false
        let hasPlanned = (calendarPlan != nil && !isRestDay && !(calendarPlan?.items.isEmpty ?? true))
        let prefersSkip = calendarPlan?.items.contains(where: {
            $0.exerciseID == "jump_rope" || $0.exerciseID == "jumping_jack" || $0.exerciseID == "high_knees"
        }) ?? false

        return MochiRoomDispatcher.resolve(
            localHour: hour,
            bodySnapshot: snapshot,
            hasPlannedWorkoutToday: hasPlanned,
            isRestDayToday: isRestDay,
            hasCompletedWorkoutToday: hasCompletedToday,
            prefersCardioSkip: prefersSkip
        )
    }

    /// 融合手表运动记录与本机日记，生成驱动 iPhone 数字人分身（墨驰）成长、表情、房间活动与 6 肌群充能的完整快照。
    func avatarEnhancement(
        for date: Date = .now,
        timeZone: TimeZone = .current
    ) async throws(TrainingFailure) -> AvatarEnhancementSnapshot {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let dayKey = Self.localDateKey(for: date, calendar: calendar)
        let dayInterval = Self.windowInterval(endingOn: date, days: 1, calendar: calendar)
        let weekInterval = Self.windowInterval(endingOn: date, days: 7, calendar: calendar)

        let allWatchSessions = ((try? await watchStore.listSummaries()) ?? []).filter { !$0.meta.isDemo }
        let watchToday = allWatchSessions.filter { dayInterval.contains($0.meta.startDate) }
        let watchWeek = allWatchSessions.filter { weekInterval.contains($0.meta.startDate) }

        let watchMinutesToday = Int((watchToday.reduce(0.0) { $0 + $1.meta.trainingDuration } / 60.0).rounded())

        // 将近 7 天手表训练会话折算为幂等成长 XP 增益，自动写入 profileStore 推动数字人进阶
        var watchEvents: [GrowthXPEvent] = []
        for session in watchWeek where session.meta.trainingDuration >= 300 {
            let sessionDayKey = Self.localDateKey(for: session.meta.startDate, calendar: calendar)
            let bonus = session.meta.trainingDuration >= 1_200
            let event = GrowthXPEvent(
                sourceKey: "watch:\(session.id.uuidString)",
                localDate: sessionDayKey,
                kind: .confirmedSet,
                bonusQualified: bonus
            )
            watchEvents.append(event)
            _ = try? await profileStore.recordGrowthEvent(event, currentLocalDate: dayKey)
        }

        let watchOnlyGrowth = AvatarGrowthEngine.evaluate(events: watchEvents, currentLocalDate: dayKey)
        let snapshot = try await bodySnapshot(
            for: date,
            isDayFinished: false,
            restingEnergyEstimateKcal: nil,
            timeZone: timeZone
        )
        let roomMoment = try await mochiRoomMoment(for: date, timeZone: timeZone)
        let weeklyTrends = try await trends(today: date, windowDays: 7, timeZone: timeZone)

        let headline: String
        if watchMinutesToday > 0 {
            headline = "今日手表记录 \(watchMinutesToday) 分钟训练，墨驰已获得充能（Lv.\(snapshot.growth.currentTier.rawValue)）"
        } else if !snapshot.highLoadZones48h.isEmpty {
            let zonesText = snapshot.highLoadZones48h.map { MuscleZoneSetCount.label(for: $0) }.sorted().joined(separator: "、")
            headline = "近 48 小时「\(zonesText)」训练充沛，墨驰正处于恢复蓄力态"
        } else if snapshot.effectiveTrainingDaysLast7 > 0 {
            headline = "本周已完成 \(snapshot.effectiveTrainingDaysLast7) 个有效训练日，墨驰当前 Lv.\(snapshot.growth.currentTier.rawValue)"
        } else {
            headline = "开启手表训练或确认保存一组训练，即可为墨驰分身充能升级"
        }

        return AvatarEnhancementSnapshot(
            localDate: dayKey,
            roomMoment: roomMoment,
            growth: snapshot.growth,
            muscleZoneLevels48h: snapshot.muscleZoneLevels,
            muscleZoneSets7d: weeklyTrends.muscleSets,
            watchSessionsTodayCount: watchToday.count,
            watchActiveMinutesToday: watchMinutesToday,
            watchBoostXP7d: watchOnlyGrowth.rawEarnedXP,
            enhancementHeadline: headline
        )
    }

    // MARK: - Helpers

    private func mergedBodyMetrics(
        in interval: DateInterval,
        timeZone: TimeZone
    ) async -> [DailyBodyMetricInput] {
        var byDate: [String: (weight: Double?, fat: Double?, energy: Double?)] = [:]

        let readings = try? await healthHistory.dailyExtendedMetrics(in: interval, timeZone: timeZone)
        await bodyMetricsStore.refreshBodyMeasurements(readings, in: interval, timeZone: timeZone)
        if let hkList = readings {
            for item in hkList {
                byDate[item.localDate] = (item.weightKg, item.bodyFatPercent, item.activeEnergyKcal)
            }
        }
        if let manualList = try? await bodyMetricsStore.allRecords() {
            for item in manualList {
                var merged = byDate[item.localDate] ?? (nil, nil, nil)
                if let w = item.weightKg { merged.weight = w }
                if let f = item.bodyFatPercent { merged.fat = f }
                if let e = item.activeEnergyKcal { merged.energy = e }
                byDate[item.localDate] = merged
            }
        }

        return byDate.keys.sorted().map { key in
            let entry = byDate[key]!
            return DailyBodyMetricInput(
                localDate: key,
                weightKg: entry.weight,
                bodyFatPercent: entry.fat,
                activeEnergyKcal: entry.energy
            )
        }
    }

    private static func localDateKey(for date: Date, calendar: Calendar) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", comps.year ?? 1970, comps.month ?? 1, comps.day ?? 1)
    }

    private static func windowInterval(endingOn today: Date, days: Int, calendar: Calendar) -> DateInterval {
        let todayStart = calendar.startOfDay(for: today)
        let start = calendar.date(byAdding: .day, value: -(max(1, days) - 1), to: todayStart) ?? todayStart
        let end = calendar.date(byAdding: .day, value: 1, to: todayStart) ?? today.addingTimeInterval(86_400)
        return DateInterval(start: start, end: end)
    }

    private static func stableWorkoutID(startedAt: Date, duration: TimeInterval) -> UUID {
        let sec = Int64(startedAt.timeIntervalSince1970.rounded())
        let dur = Int64(duration.rounded())
        var bytes = [UInt8](repeating: 0, count: 16)
        withUnsafeBytes(of: sec.bigEndian) { src in
            for i in 0..<8 { bytes[i] = src[i] }
        }
        withUnsafeBytes(of: dur.bigEndian) { src in
            for i in 0..<8 { bytes[8 + i] = src[i] }
        }
        return UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3],
            bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11],
            bytes[12], bytes[13], bytes[14], bytes[15]
        ))
    }
}
