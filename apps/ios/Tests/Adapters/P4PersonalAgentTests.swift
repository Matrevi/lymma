import Foundation
import Testing
import TrainingCore
@testable import LymmaPhone

private actor StubAgentRemoteTransport: AgentRemoteTransport {
    var delayNanoseconds: UInt64 = 0
    var failOffline = false
    var decidedCardIDs: [UUID] = []
    var remoteReply = "云端墨驰建议先做 3 组划船平衡背部。"
    var remoteCards: [AgentDecisionCard] = []
    var trace: AgentToolTrace?

    func setDelay(_ ns: UInt64) { delayNanoseconds = ns }
    func setOffline(_ offline: Bool) { failOffline = offline }
    func setRemoteCards(_ cards: [AgentDecisionCard]) { remoteCards = cards }
    func setTrace(_ value: AgentToolTrace?) { trace = value }

    func sendTurn(
        sessionID: String?,
        scene: AgentScene,
        userMessage: String,
        inputKind: AgentMessageInputKind,
        context: DesensitizedAgentContext,
        idempotencyKey: String,
        timeoutSeconds: TimeInterval
    ) async throws -> AgentRemoteTurnResponse {
        if delayNanoseconds > 0 {
            try await Task.sleep(nanoseconds: delayNanoseconds)
        }
        if failOffline {
            throw OfflineAgentTransport.OfflineError()
        }
        return AgentRemoteTurnResponse(
            runID: "run_stub_1",
            sessionID: sessionID ?? "sess_stub_1",
            reply: remoteReply,
            sourceMode: .cloudPersonalized,
            cards: remoteCards,
            toolTrace: trace
        )
    }

    func cancelRun(runID: String) async {}

    func decideCard(
        cardID: UUID,
        decision: DecisionCardStatus,
        feedback: CardFeedbackSignal,
        idempotencyKey: String
    ) async throws {
        if failOffline {
            throw OfflineAgentTransport.OfflineError()
        }
        decidedCardIDs.append(cardID)
    }

    func evaluateProactive(trigger: ProactiveTrigger) async throws -> AgentRemoteProactiveResponse {
        if failOffline {
            throw OfflineAgentTransport.OfflineError()
        }
        return AgentRemoteProactiveResponse(
            decision: .notify,
            reason: "cloud_proactive",
            messageText: "早安！今天有上肢训练，在家用哑铃练还是去健身房？",
            trackedContent: nil
        )
    }

    func fetchMemory() async throws -> AgentMemorySnapshot {
        if failOffline {
            throw OfflineAgentTransport.OfflineError()
        }
        return AgentMemorySnapshot(
            profileRevision: 2,
            profileSummary: ["goal": "muscle_gain"],
            summaries: [],
            trackingItems: [],
            learnedRules: [
                LearnedRuleSnapshot(
                    id: "rule_1",
                    state: "active",
                    kindKey: "mute_this_kind:plan_diff",
                    ruleText: "减少周计划低价值提醒",
                    seenCount: 2,
                    timeWindow: nil,
                    updatedAt: "2026-12-19T08:00:00Z"
                )
            ]
        )
    }

    func deleteMemory(targetType: String?, targetID: String?, clearAll: Bool) async throws {
        if failOffline {
            throw OfflineAgentTransport.OfflineError()
        }
    }
}

@Suite("PB-P4 Personal Agent 端侧闭环测试")
struct P4PersonalAgentTests {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appending(path: "lymma-p4-agent-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test func todayCalendarIntent() {
        for text in ["我今天见什么部位呢", "我今天练什么部位呢", "今天练什么？", "今日训练计划",
                     "今晚休息吗", "查看我的训练日历", "你怎么没有调日历？", "为什么没查训练日历", "查一下日历",
                     "把刚才的建议放入日历", "我今天应该训练哪个部位？", "今天安排了什么训练？", "今天应该练哪里",
                     "看看今天运动安排", "我今天有什么运动？", "帮我看一下今天的健身计划", "帮我看看今天的日历，我练什么部位",
                     "今日健身课表", "今天有运动吗", "今晚有哪些课？", "我今天的计划",
                     "今天练什么部位，顺便排进日历", "那就把刚才的建议排进日历", "只查今天练什么，不要排进日历"] {
            #expect(AgentContextProjector.needsTodayCalendar(text), "\(text)")
        }
        for text in ["你好", "今天见什么客户？", "帮我安排今天的会议", "日历在哪看？", "明天练什么",
                     "今天怎么安排晚餐", "看一下系统日历", "今天的减脂计划", "今天练什么，别查日历", "如何查看日历",
                     "不要看训练日历，今天练哪个部位", "帮我排下周的训练日历", "今天腿疼怎么练",
                     "今天运动后吃什么", "帮我看看明天运动安排", "今天去健身房要带什么",
                     "不需要参考日历，今天练什么", "今天要安排什么工作", "我今天的旅行计划"] {
            #expect(!AgentContextProjector.needsTodayCalendar(text), "\(text)")
        }
    }

    @Test func todayCalendarProjection() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let plans = LocalPlanStore(folder: dir.appending(path: "Plans"))
        let journal = LocalJournal(folder: dir.appending(path: "Journal"))
        let meals = LocalNutritionStore(folder: dir.appending(path: "Nutrition"))
        let instant = try #require(ISO8601DateFormatter().date(from: "2026-12-19T16:15:00Z"))
        let zone = try #require(TimeZone(secondsFromGMT: 8 * 3600))
        let today = "2026-12-20"
        let prompt = "我今天见什么部位呢"
        let projector = AgentContextProjector(journal: journal, planStore: plans, nutritionStore: meals, now: { instant })
        let withGoals = AgentContextProjector(journal: journal, planStore: plans, nutritionStore: meals,
                                               trainingGoals: { TrainingGoals() }, now: { instant })
        let empty = try await projector.project(timeZone: zone, prompt: prompt)
        #expect(empty.todayCalendar?.status == "empty" && empty.todayCalendar?.localDate == today)
        let cycle = try await withGoals.project(timeZone: zone, prompt: prompt)
        #expect(cycle.todayCalendar?.exerciseIDs == TrainingFocus.legs.exercises.map(\.canonicalExerciseID))
        _ = try await plans.saveCalendarPlans([.restDay(localDate: today, note: "私有备注")])
        let rest = try await withGoals.project(timeZone: zone, prompt: "你怎么没有调日历？")
        #expect(rest.todayCalendar?.status == "rest" && rest.todayCalendar?.exerciseIDs == [])
        let titled = CalendarDayPlan(localDate: today, title: "私有标题")
        _ = try await plans.saveCalendarPlans([titled])
        let training = try await projector.project(timeZone: zone, prompt: prompt)
        #expect(training.todayCalendar?.status == "training" && training.todayCalendar?.exerciseIDs == [])

        var day = titled
        day.note = "私有备注"
        day.items = ExerciseCatalog.all.prefix(10).map {
            PlanExerciseItem(exerciseID: $0.id, targetSets: 2, targetRepsMin: 8, targetRepsMax: 10)
        }
        let book = try await plans.saveCalendarPlans([day, .restDay(localDate: "2026-12-21")])
        let context = try await projector.project(timeZone: zone, prompt: prompt)
        #expect(context.calendarScheduleRevision == book.revision)
        #expect(context.todayCalendar?.exerciseIDs == day.items.prefix(8).map(\.exerciseID))
        let json = String(decoding: try JSONEncoder().encode(context), as: UTF8.self)
        #expect(json.contains("todayCalendar") && !json.contains("私有") && !json.contains("2026-12-21"))
        let unrelated = try await projector.project(timeZone: zone, prompt: "晚餐吃什么")
        #expect(!String(decoding: try JSONEncoder().encode(unrelated), as: UTF8.self).contains("todayCalendar"))
        #expect(try await plans.calendarSchedule() == book)
    }

    @Test("AgentContextProjector 隐私防火墙绝不序列化体重、身高、年龄或心率等敏感字段")
    func testContextProjectorPrivacyFirewall() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let journal = LocalJournal(folder: dir.appending(path: "Journal"))
        let planStore = LocalPlanStore(folder: dir.appending(path: "Plans"))
        let nutritionStore = LocalNutritionStore(folder: dir.appending(path: "Nutrition"))

        // 刻意写入身高、体重、年龄和过敏原，验证投影结果仅含白名单脱敏字段
        _ = try await planStore.saveProfile(
            TrainingProfile(
                goal: .muscleGain,
                daysPerWeek: 4,
                experience: .intermediate,
                equipmentEnvironment: .dumbbellHome,
                avoidZones: [.shoulders],
                heightCm: 178.5,
                weightKg: 73.2,
                ageYears: 29
            ),
            regenerateWeeklyPlan: true
        )
        try await nutritionStore.updatePreferences(DietaryPreferences(excludedAllergens: [.nuts]))

        let projector = AgentContextProjector(journal: journal, planStore: planStore, nutritionStore: nutritionStore)
        let snapshot = try await projector.project()

        let jsonData = try JSONEncoder().encode(snapshot)
        let jsonText = String(decoding: jsonData, as: UTF8.self)

        #expect(snapshot.goal == .muscleGain)
        #expect(snapshot.avoidZones == ["mat_shoulders"])
        #expect(snapshot.excludedAllergens == ["nuts"])
        #expect(!jsonText.contains("weightKg"))
        #expect(!jsonText.contains("73.2"))
        #expect(!jsonText.contains("heightCm"))
        #expect(!jsonText.contains("178.5"))
        #expect(!jsonText.contains("ageYears"))
        #expect(!jsonText.contains("heartRate"))
        #expect(!jsonText.contains("bodyFat"))
        #expect(!jsonText.contains("hkWorkoutUUID"))
    }

    @Test func testMuscleLoadProjectionKeepsReferenceOutOfHistory() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let now = Date(timeIntervalSince1970: 1_797_739_200)
        let zone = try #require(TimeZone(secondsFromGMT: 0))
        let folder = dir.appending(path: "Journal")
        let journal = LocalJournal(folder: folder, now: { now })
        let plans = LocalPlanStore(folder: dir.appending(path: "Plans"))
        let projector = AgentContextProjector(journal: journal, planStore: plans,
                                              nutritionStore: LocalNutritionStore(folder: dir.appending(path: "Nutrition")),
                                              now: { now })
        let empty = try await projector.project(timeZone: zone)
        #expect(empty.muscleLoadSource == "reference")
        #expect(empty.muscleLoadLevels == ["mat_chest": "red", "mat_shoulders": "orange", "mat_back": "yellow",
                                           "mat_legs": "red", "mat_abs": "green", "mat_arms": "yellow"])
        #expect(empty.muscleLoadSets == ["mat_chest": 9, "mat_shoulders": 6, "mat_back": 4,
                                         "mat_legs": 10, "mat_abs": 2, "mat_arms": 5])
        #expect(empty.recent7dMuscleSets.isEmpty && empty.recent30dMuscleSets.isEmpty)
        #expect(empty.activeTrainingDaysLast7 == 0 && empty.highLoadZones48h.isEmpty)
        let wire = try JSONEncoder().encode(empty)
        let object = try JSONSerialization.jsonObject(with: wire)
        var oldWire = try #require(object as? [String: Any])
        #expect(oldWire["muscleLoadSets"] as? [String: Int] == empty.muscleLoadSets)
        #expect(oldWire["importedMovements"] == nil)
        oldWire.removeValue(forKey: "muscleLoadSets")
        let legacy = try JSONDecoder().decode(DesensitizedAgentContext.self, from: JSONSerialization.data(withJSONObject: oldWire))
        #expect(legacy.muscleLoadSets == nil && legacy.muscleLoadLevels == empty.muscleLoadLevels)
        #expect(!FileManager.default.fileExists(atPath: folder.appending(path: "journal.json").path))
        let range = DateInterval(start: .distantPast, end: .distantFuture)
        #expect(try await journal.sets(in: range).isEmpty)

        _ = try await plans.saveCalendarPlans([.restDay(localDate: empty.localDate)])
        let rest = try await projector.project(timeZone: zone)
        #expect(rest.muscleLoadLevels == nil && rest.muscleLoadSource == nil && rest.muscleLoadSets == nil)
        let oldJSON = try JSONEncoder().encode(rest)
        #expect(!String(decoding: oldJSON, as: UTF8.self).contains("muscleLoad"))
        #expect(try JSONDecoder().decode(DesensitizedAgentContext.self, from: oldJSON) == rest)
        for i in 0..<3 {
            let draft = SetDraft(setID: UUID(), sessionID: nil, exerciseID: "Crunches", exerciseVersion: 1,
                                 finishedAt: now.addingTimeInterval(-Double(i + 1) * 86_400), detectedReps: 8)
            _ = try await journal.confirm(draft, reps: 8, expectedRevision: 0)
        }
        let recorded = try await projector.project(timeZone: zone)
        #expect(recorded.muscleLoadSource == "recorded")
        #expect(recorded.muscleLoadLevels?["mat_abs"] == "yellow" && recorded.muscleLoadLevels?["mat_chest"] == "green")
        #expect(recorded.muscleLoadSets == ["mat_chest": 0, "mat_shoulders": 0, "mat_back": 0,
                                            "mat_legs": 0, "mat_abs": 3, "mat_arms": 0])
        #expect(recorded.recent7dMuscleSets == ["mat_abs": 3])
        let encoded = String(decoding: try JSONEncoder().encode(recorded), as: UTF8.self)
        let confirmed = try await journal.sets(in: range)
        #expect(confirmed.allSatisfy { !encoded.contains($0.draft.setID.uuidString) })
        let latest = try #require(confirmed.first)
        try await journal.delete(setID: latest.draft.setID, expectedRevision: latest.revision)
        let corrected = try await projector.project(timeZone: zone)
        #expect(corrected.muscleLoadLevels?["mat_abs"] == "green" && corrected.recent7dMuscleSets == ["mat_abs": 2])
        #expect(corrected.muscleLoadSets?["mat_abs"] == 2 && corrected.muscleLoadSets?["mat_legs"] == 0)
        try Data("!".utf8).write(to: folder.appending(path: "journal.json"))
        let unavailable = try await projector.project(timeZone: zone)
        #expect(unavailable.muscleLoadSource == nil && unavailable.muscleLoadLevels == nil && unavailable.muscleLoadSets == nil)
    }

    @Test func importedFatLossTrendUsesRecentFortnightWithoutChangingActivity() throws {
        let calendar = SportDates.calendar
        let date = try #require(calendar.date(from: DateComponents(year: 2027, month: 1, day: 3, hour: 8)))
        let key = SportDates.key(date)
        let trend = FatLossTrend.imported(endingAt: key)
        let curve = trend.bodyMetrics
        #expect(curve.map(\.localDate) == TrainingAnalyticsEngine.windowDateKeys(endingAt: key, count: 28))
        #expect(curve.first?.weightKg == 70.8 && curve.last?.weightKg == 69.1)
        #expect(curve.first?.bodyFatPercent == 22.8 && curve.last?.bodyFatPercent == 22.0)
        #expect(curve.suffix(14).compactMap(\.weightKg).allSatisfy { (69.0...69.2).contains($0) })
        #expect(trend.assessment.status == .suspectedPlateau && trend.assessment.calorieBand == .nearMaintenance)
        #expect(trend.assessment.activeTrainingDaysLast14 == 6)
        #expect(trend.assessment.trackedBodyDaysLast28 == 14)
        let full = TrainingInsightEngine.evaluatePlateau(todayLocalDate: key, bodyMetrics: curve,
            activeTrainingDaysLast14: 6, recentDailyIntakeKcal: [], dailyCalorieGoal: nil)
        #expect(full.status == .progressing)
        for range in [7, 30, 90] {
            let snapshot = try TrainingAnalyticsEngine.buildTrends(todayLocalDate: key, windowDays: range,
                                                                    sets: [], durations: [], bodyMetrics: [])
            let history = SportHistory(today: date, records: [], fixtures: false, liveSnapshot: snapshot, fatLossTrend: trend)
            #expect(history.points(.weight, days: range).compactMap(\.value) == curve.suffix(range).compactMap(\.weightKg))
            #expect(history.points(.fat, days: range).compactMap(\.value) == curve.suffix(range).compactMap(\.bodyFatPercent))
            #expect(history.hasNoTraining(days: range))
        }
        let measured = try TrainingAnalyticsEngine.buildTrends(todayLocalDate: key, windowDays: 30, sets: [],
            durations: [], bodyMetrics: [.init(localDate: key, weightKg: 66.5)])
        let history = SportHistory(today: date, records: [], fixtures: false, liveSnapshot: measured, fatLossTrend: trend)
        for range in [7, 30, 90] {
            let weights = history.points(.weight, days: range).compactMap(\.value)
            #expect(weights.count == min(range, 28) && weights.last == 66.5)
            #expect(history.points(.fat, days: range).compactMap(\.value).count == min(range, 28))
        }
    }

    @Test func fatLossTrendAndProjectionSwitchToMeasuredDataWithoutFillingGaps() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let date = try #require(SportDates.calendar.date(from: DateComponents(year: 2027, month: 1, day: 3, hour: 8)))
        let key = SportDates.key(date)
        let metricsFolder = dir.appending(path: "Body")
        let store = LocalBodyMetricsStore(folder: metricsFolder, now: { date })
        let mealsFolder = dir.appending(path: "Meals")
        let nutrition = LocalNutritionStore(folder: mealsFolder)
        let before = try await nutrition.optionalDailySummary(for: key)
        let projector = AgentContextProjector(journal: LocalJournal(folder: dir.appending(path: "Journal")),
            planStore: LocalPlanStore(folder: dir.appending(path: "Plans")), nutritionStore: nutrition,
            bodyMetricsStore: store, now: { date })
        let original = try await projector.project()
        #expect(original.plateauStatus == "suspected_plateau" && original.calorieBalanceBand == "near_maintenance")
        #expect(original.activeTrainingDaysLast7 == 0)
        #expect(original.trackedBodyDaysLast28 == 28 && original.activeTrainingDaysLast14 == 6)
        #expect(original.trackedIntakeDaysLast7 == 7)
        let payload = String(decoding: try JSONEncoder().encode(original), as: UTF8.self)
        #expect(!["69.1", "70.8", "22.8", "bodyMetrics", "weightKg", "bodyFatPercent", "2000"].contains { payload.contains($0) })
        #expect(try await store.allRecords().isEmpty)
        let daily = try await nutrition.optionalDailySummary(for: key)
        #expect(daily == before && daily.confirmedMealCount == 0)
        #expect(!FileManager.default.fileExists(atPath: mealsFolder.appending(path: "nutrition.json").path))
        _ = try await store.saveActiveEnergyKcal(0, for: key)
        let energyOnly = try await projector.project()
        #expect(energyOnly.plateauStatus == "suspected_plateau")
        _ = try await store.saveBodyFatPercent(23.6, for: key)
        let sparse = await FatLossTrend.load(endingAt: key, bodyMetricsStore: store, nutritionStore: nutrition,
                                              activeTrainingDaysLast14: 0)
        #expect(sparse?.isImported == false && sparse?.bodyMetrics.count == 28)
        #expect(sparse?.bodyMetrics.first?.weightKg == 70.8 && sparse?.bodyMetrics.last?.bodyFatPercent == 23.6)
        #expect(sparse?.bodyMetrics.first?.bodyFatPercent == 24.4)
        let single = try await projector.project()
        #expect(single.plateauStatus == "suspected_plateau" && single.calorieBalanceBand == "near_maintenance")
        for (index, day) in TrainingAnalyticsEngine.windowDateKeys(endingAt: key, count: 14).enumerated() {
            _ = try await store.saveWeight(72.0 - 0.1 * Double(index), for: day)
        }
        let dropping = try await projector.project()
        #expect(dropping.plateauStatus == "progressing")
        let other = LocalBodyMetricsStore(folder: dir.appending(path: "Other"))
        let isolated = await FatLossTrend.load(endingAt: key, bodyMetricsStore: other, nutritionStore: nutrition,
                                                activeTrainingDaysLast14: 0)
        #expect(isolated?.isImported == true && isolated?.assessment.status == .suspectedPlateau)
        try Data("!".utf8).write(to: metricsFolder.appending(path: "body_metrics.json"))
        let unavailable = try await projector.project()
        #expect(unavailable.plateauStatus == "insufficient_data" && unavailable.trackedBodyDaysLast28 == nil)
    }

    @Test func bodyFatSingleDayAndHealthReadingsPreserveEveryMeasuredField() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let calendar = SportDates.calendar
        let date = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 20)))
        let today = "2026-12-20"
        let store = LocalBodyMetricsStore(folder: dir.appending(path: "Metrics"))
        let nutrition = LocalNutritionStore(folder: dir.appending(path: "Nutrition"))
        _ = try await store.saveBodyFatPercent(15.9, for: today)
        let sample = await FatLossTrend.load(endingAt: today, bodyMetricsStore: store,
                                             nutritionStore: nutrition, activeTrainingDaysLast14: 0)
        let single = try #require(sample)
        #expect(single.bodyMetrics.last?.bodyFatPercent == 15.9)
        #expect(single.bodyMetrics.first?.bodyFatPercent == 16.7)
        let lastWeek = single.bodyMetrics.suffix(7).compactMap(\.bodyFatPercent)
        #expect(lastWeek.count == 7 && lastWeek.allSatisfy { (15.8...16.0).contains($0) })
        #expect(single.bodyMetrics.compactMap(\.weightKg).count == 28)
        let interval = try #require(calendar.dateInterval(of: .month, for: date))
        let rows = [ExtendedHealthDaySample(localDate: today, weightKg: 65.3, bodyFatPercent: 21.2),
                    ExtendedHealthDaySample(localDate: "2026-12-17", weightKg: 65.1, bodyFatPercent: 16.2),
                    ExtendedHealthDaySample(localDate: "2026-12-21", bodyFatPercent: 21.0)]
        await store.refreshBodyMeasurements(rows, in: interval, timeZone: calendar.timeZone)
        _ = try await store.saveWeight(65.8, for: "2026-12-17")
        _ = try await store.saveWeight(68.0, for: "2026-11-01")
        let before = try await store.allRecords()
        let loaded = await FatLossTrend.load(endingAt: today, bodyMetricsStore: store,
                                             nutritionStore: nutrition, activeTrainingDaysLast14: 0)
        let merged = try #require(loaded)
        #expect(merged.bodyMetrics.count == 29 && Set(merged.bodyMetrics.map(\.localDate)).count == 29)
        #expect(merged.bodyMetrics.last?.weightKg == 65.3 && merged.bodyMetrics.last?.bodyFatPercent == 15.9)
        let earlier = try #require(merged.bodyMetrics.first { $0.localDate == "2026-12-17" })
        #expect(earlier.weightKg == 65.8 && earlier.bodyFatPercent == 16.2)
        let history = SportHistory(today: date, records: [], fixtures: false, fatLossTrend: merged)
        #expect(history.points(.weight, days: 90).compactMap(\.value).first == 68.0)
        for range in [7, 30, 90] {
            let points = history.points(.fat, days: range).filter { $0.value != nil }
            let days = merged.bodyMetrics.suffix(min(range, 28))
            #expect(points.map { SportDates.key($0.date) } == days.map(\.localDate))
            #expect(points.compactMap(\.value) == days.compactMap(\.bodyFatPercent))
        }
        #expect(try await store.allRecords() == before)
        let readings = await store.availableBodyMeasurements(timeZone: calendar.timeZone)
        await store.refreshBodyMeasurements(Array(rows.reversed()), in: interval, timeZone: calendar.timeZone)
        let repeated = await store.availableBodyMeasurements(timeZone: calendar.timeZone)
        #expect(repeated == readings)
        let changed = [ExtendedHealthDaySample(localDate: today, weightKg: 65.9, bodyFatPercent: 17.0)]
        await store.refreshBodyMeasurements(changed, in: interval, timeZone: calendar.timeZone)
        let corrected = await FatLossTrend.load(endingAt: today, bodyMetricsStore: store, nutritionStore: nutrition,
                                                 activeTrainingDaysLast14: 0)
        #expect(corrected?.bodyMetrics.last?.weightKg == 65.9 && corrected?.bodyMetrics.last?.bodyFatPercent == 15.9)
        await store.refreshBodyMeasurements(nil, in: interval, timeZone: calendar.timeZone)
        let cleared = await store.availableBodyMeasurements(timeZone: calendar.timeZone)
        #expect(cleared.isEmpty)
    }

    @Test func plateauToolTraceSurvivesTurnWithoutValidatingACard() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let transport = StubAgentRemoteTransport()
        let trace = AgentToolTrace(name: "analyze_fat_loss_plateau", callId: "synthetic-tool",
            invokedBy: "server", plateauStatus: "suspected_plateau", calorieBalanceBand: "near_maintenance",
            recommendation: "review_portions", trackedBodyDaysLast28: 28, activeTrainingDaysLast14: 6,
            trackedIntakeDaysLast7: 7)
        let agent = CloudAgentAdapter(accountKey: "isolated", journal: LocalJournal(folder: dir.appending(path: "Journal")),
            planStore: LocalPlanStore(folder: dir.appending(path: "Plans")),
            nutritionStore: LocalNutritionStore(folder: dir.appending(path: "Nutrition")),
            store: LocalAgentStore(folder: dir, accountKey: "isolated"), transport: transport)
        for prompt in ["帮我分析最近的减脂趋势，有没有进入平台期？", "你好"] {
            let expected = prompt == "你好" ? nil : trace
            await transport.setTrace(expected)
            var answer: AgentSessionMessage?
            var phases = [String]()
            let stream = await agent.sendTurn(scene: .general, prompt: prompt)
            for await event in stream {
                if case .phase(let code) = event { phases.append(code) }
                if case .completed(_, let message) = event { answer = message }
            }
            let completed = try #require(answer)
            #expect(completed.toolTrace == expected && completed.cardIDs.isEmpty)
            #expect(!phases.contains("validating_card"))
            let history = try await agent.conversationHistory()
            #expect(history.last?.toolTrace == expected)
            let data = try JSONEncoder().encode(completed)
            #expect(try JSONDecoder().decode(AgentSessionMessage.self, from: data).toolTrace == expected)
        }
    }

    @Test("LocalAgentStore 支持消息幂等、未读计数与清空对话不关闭每日留言")
    func testLocalAgentStoreConversationAndScheduleIsolation() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = LocalAgentStore(folder: dir.appending(path: "Agent"), accountKey: "alice@example.com")
        try await store.saveDailyBriefSchedule(DailyBriefSchedule(enabled: true, hour: 8, minute: 30, notifySystem: false))
        try await store.saveDraftText("草稿未发送")

        let msg1 = AgentSessionMessage(
            idempotencyKey: "k-1",
            role: .proactive,
            inputKind: .systemBrief,
            text: "早安，今天练什么？",
            isRead: false
        )
        _ = try await store.appendMessage(msg1)
        _ = try await store.appendMessage(msg1) // 重复 key 幂等去重

        #expect(try await store.messages().count == 1)
        #expect(try await store.unreadCount() == 1)

        try await store.markRead(upTo: msg1.id)
        #expect(try await store.unreadCount() == 0)

        // 清空对话应清理消息与草稿，但保留每日留言设置
        try await store.clearConversation()
        #expect(try await store.messages().isEmpty)
        #expect(try await store.draftText().isEmpty)
        let schedule = try await store.dailyBriefSchedule()
        #expect(schedule.enabled == true)
        #expect(schedule.hour == 8 && schedule.minute == 30)
    }

    @Test("DecisionCardExecutor 强制执行 887 动作库校验、过敏原硬过滤与版本乐观锁且不改 LocalJournal")
    func testDecisionCardExecutorGuardsAndAtomicCommit() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let planStore = LocalPlanStore(folder: dir.appending(path: "Plans"))
        let nutritionStore = LocalNutritionStore(folder: dir.appending(path: "Nutrition"))
        let agentStore = LocalAgentStore(folder: dir.appending(path: "Agent"), accountKey: "acct-1")
        let executor = DecisionCardExecutor(
            accountKey: "acct-1",
            planStore: planStore,
            nutritionStore: nutritionStore,
            agentStore: agentStore
        )

        let initialPlan = try await planStore.weeklyPlan()

        let retired = AgentDecisionCard(accountKey: "acct-1", kind: .retiredCartEdit, sourceMode: .localTier1,
                                        title: "旧草稿", rationale: "仅兼容读取")
        try await agentStore.upsertCard(retired)
        #expect(try await agentStore.pendingCards().isEmpty)
        await #expect(throws: TrainingFailure.invalidInput) { _ = try await executor.apply(retired) }
        #expect(try await planStore.weeklyPlan().revision == initialPlan.revision)

        // 1. 幻觉动作 ID 拦截
        let hallucinatedCard = AgentDecisionCard(
            accountKey: "acct-1",
            kind: .planDiff,
            sourceMode: .cloudPersonalized,
            title: "非法动作",
            rationale: "测试拦截",
            expectedPlanRevision: initialPlan.revision,
            operations: [.add(weekday: nil, item: PlanExerciseItem(exerciseID: "nonexistent_move_xyz"))]
        )
        await #expect(throws: TrainingFailure.invalidInput) {
            _ = try await executor.apply(hallucinatedCard)
        }

        // 2. 过期卡片拦截
        let expiredCard = AgentDecisionCard(
            accountKey: "acct-1",
            kind: .planDiff,
            sourceMode: .cloudPersonalized,
            title: "已过期",
            rationale: "测试过期",
            expectedPlanRevision: initialPlan.revision,
            operations: [.add(weekday: nil, item: PlanExerciseItem(exerciseID: "dumbbell_bicep_curl"))],
            expiresAt: Date.now.addingTimeInterval(-60)
        )
        await #expect(throws: TrainingFailure.staleRevision) {
            _ = try await executor.apply(expiredCard)
        }

        // 3. 乐观锁冲突拦截并记录 conflict_dropped 到反馈出站队列
        let staleCard = AgentDecisionCard(
            accountKey: "acct-1",
            kind: .planDiff,
            sourceMode: .cloudPersonalized,
            title: "旧版本",
            rationale: "测试版本冲突",
            expectedPlanRevision: initialPlan.revision + 99,
            operations: [.add(weekday: nil, item: PlanExerciseItem(exerciseID: "dumbbell_bicep_curl"))]
        )
        await #expect(throws: TrainingFailure.staleRevision) {
            _ = try await executor.apply(staleCard)
        }
        #expect(try await agentStore.pendingFeedbackItems().contains(where: { $0.decision == .conflictDropped }))

        // 4. 合法卡片原子提交至周计划，版本递增并写入 feedback_outbox
        let validCard = AgentDecisionCard(
            accountKey: "acct-1",
            kind: .planDiff,
            sourceMode: .cloudPersonalized,
            title: "加入哑铃弯举",
            rationale: "补充手臂刺激",
            expectedPlanRevision: initialPlan.revision,
            operations: [.add(weekday: nil, item: PlanExerciseItem(exerciseID: "dumbbell_bicep_curl", targetSets: 3))]
        )
        let outcome = try await executor.apply(validCard, feedback: .remindSooner)
        if case .appliedWeeklyPlan(let updatedPlan) = outcome {
            #expect(updatedPlan.revision == initialPlan.revision + 1)
            #expect(updatedPlan.days.flatMap(\.items).contains(where: { $0.exerciseID == "dumbbell_bicep_curl" }))
        } else {
            Issue.record("预期返回 .appliedWeeklyPlan")
        }
    }

    @Test("CloudAgentAdapter 超时降级 Tier-1、离线反馈重放与主动留言静默保护")
    func testCloudAgentAdapterTimeoutFallbackAndProactiveGuards() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let journal = LocalJournal(folder: dir.appending(path: "Journal"))
        let planStore = LocalPlanStore(folder: dir.appending(path: "Plans"))
        let nutritionStore = LocalNutritionStore(folder: dir.appending(path: "Nutrition"))
        let agentStore = LocalAgentStore(folder: dir.appending(path: "Agent"), accountKey: "acct-2")
        let transport = StubAgentRemoteTransport()

        let plan = try await planStore.weeklyPlan()
        let volume = PlanExerciseItem(exerciseID: "dumbbell_bicep_curl", targetSets: 10)
        _ = try await planStore.applyPlanOperations([.add(weekday: .monday, item: volume)], expectedRevision: plan.revision)
        // 模拟慢请求超过 0.3s 超时阈值，验证自动降级至本机 Tier-1 规则引擎
        await transport.setDelay(1_500_000_000)
        let adapter = CloudAgentAdapter(
            accountKey: "acct-2",
            journal: journal,
            planStore: planStore,
            nutritionStore: nutritionStore,
            store: agentStore,
            transport: transport,
            timeoutSeconds: 0.3
        )

        var receivedDegraded = false
        let stream = await adapter.sendTurn(scene: .planCoach, prompt: "帮我优化今天计划")
        for await event in stream {
            if case .degraded(let reason, let msg, let cards) = event {
                receivedDegraded = true
                #expect(reason == "offline_or_timeout_fallback")
                #expect(msg.sourceMode == .localTier1)
                #expect(cards.first?.kind == .planDiff)
            }
        }
        #expect(receivedDegraded)

        // 离线采纳卡片后反馈暂存 outbox；网络恢复后 flushPendingFeedback 自动重放
        await transport.setDelay(0)
        await transport.setOffline(true)
        let pending = try await adapter.pendingCards()
        let firstCard = try #require(pending.first)
        _ = try await adapter.applyCard(firstCard, feedback: .remindSooner)
        #expect(try await agentStore.pendingFeedbackItems().count == 1)

        await transport.setOffline(false)
        let flushed = await adapter.flushPendingFeedback()
        #expect(flushed == 1)
        #expect(try await agentStore.pendingFeedbackItems().isEmpty)

        // 主动留言：不适静音、静默时段暂缓、同一天最多 1 条
        let quiet = try await adapter.evaluateProactive(
            trigger: ProactiveTrigger(kind: .dailyBrief, localDate: "2026-12-19", localHour: 23)
        )
        #expect(quiet.decision == .track)

        let firstBrief = try await adapter.evaluateProactive(
            trigger: ProactiveTrigger(kind: .dailyBrief, localDate: "2026-12-19", localHour: 9, plannedTitleToday: "上肢训练")
        )
        #expect(firstBrief.decision == .notify)
        #expect(firstBrief.message != nil)

        let secondBrief = try await adapter.evaluateProactive(
            trigger: ProactiveTrigger(kind: .dailyBrief, localDate: "2026-12-19", localHour: 18, hasCompletedWorkoutToday: true)
        )
        #expect(secondBrief.decision == .silent)
    }

    @Test("DecisionCardExecutor 支持 calendarPlan 原子写入 LocalPlanStore、防幻觉校验与乐观锁冲突保护")
    func testDecisionCardExecutorCalendarPlanCommitAndOptimisticLock() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let planStore = LocalPlanStore(folder: dir.appending(path: "Plans"))
        let nutritionStore = LocalNutritionStore(folder: dir.appending(path: "Nutrition"))
        let agentStore = LocalAgentStore(folder: dir.appending(path: "Agent"), accountKey: "acct-cal")
        let executor = DecisionCardExecutor(
            accountKey: "acct-cal",
            planStore: planStore,
            nutritionStore: nutritionStore,
            agentStore: agentStore
        )

        let initialBook = try await planStore.calendarSchedule()

        // 1. 幻觉动作 ID 拦截
        let badExerciseCard = AgentDecisionCard(
            accountKey: "acct-cal",
            kind: .calendarPlan,
            sourceMode: .cloudPersonalized,
            title: "非法日历",
            rationale: "测试拦截",
            expectedCalendarRevision: initialBook.revision,
            calendarPlans: [
                CalendarDayPlan(
                    localDate: "2026-12-20",
                    title: "非法训练",
                    items: [PlanExerciseItem(exerciseID: "mars_gravity_squat", targetSets: 3)]
                )
            ]
        )
        await #expect(throws: TrainingFailure.invalidInput) {
            _ = try await executor.apply(badExerciseCard)
        }

        // 2. 非法日期拦截
        let badDateCard = AgentDecisionCard(
            accountKey: "acct-cal",
            kind: .calendarPlan,
            sourceMode: .cloudPersonalized,
            title: "非法日期",
            rationale: "测试日期校验",
            expectedCalendarRevision: initialBook.revision,
            calendarPlans: [CalendarDayPlan.restDay(localDate: "2026-02-30")]
        )
        await #expect(throws: TrainingFailure.invalidInput) {
            _ = try await executor.apply(badDateCard)
        }

        // 3. 合法多日日历草案原子提交
        let validCard = AgentDecisionCard(
            accountKey: "acct-cal",
            kind: .calendarPlan,
            sourceMode: .cloudPersonalized,
            title: "未来两天日历排期",
            rationale: "背臂力量结合一天恢复",
            actionLabel: "确认写入日历",
            expectedCalendarRevision: initialBook.revision,
            calendarPlans: [
                CalendarDayPlan(
                    localDate: "2026-12-20",
                    title: "背臂平衡训练",
                    note: "注意顶峰收缩",
                    items: [
                        PlanExerciseItem(exerciseID: "single_arm_dumbbell_row", targetSets: 3, targetRepsMin: 8, targetRepsMax: 10),
                        PlanExerciseItem(exerciseID: "dumbbell_bicep_curl", targetSets: 3, targetRepsMin: 10, targetRepsMax: 12)
                    ]
                ),
                CalendarDayPlan.restDay(localDate: "2026-12-21", note: "散步恢复")
            ]
        )
        let outcome = try await executor.apply(validCard)
        await #expect(throws: TrainingFailure.staleRevision) {
            _ = try await planStore.saveCalendarPlans(validCard.calendarPlans, expectedRevision: initialBook.revision)
        }
        if case .appliedCalendarSchedule(let updatedBook) = outcome {
            #expect(updatedBook.revision == initialBook.revision + 1)
            #expect(updatedBook.plans["2026-12-20"]?.title == "背臂平衡训练")
            #expect(updatedBook.plans["2026-12-20"]?.items.count == 2)
            #expect(updatedBook.plans["2026-12-21"]?.isRestDay == true)
        } else {
            Issue.record("预期返回 .appliedCalendarSchedule")
        }

        // 4. 过期 expectedCalendarRevision 触发乐观锁冲突并记录 conflict_dropped
        let staleCard = AgentDecisionCard(
            accountKey: "acct-cal",
            kind: .calendarPlan,
            sourceMode: .cloudPersonalized,
            title: "旧版本日历草案",
            rationale: "测试冲突保护",
            expectedCalendarRevision: initialBook.revision,
            calendarPlans: [CalendarDayPlan.restDay(localDate: "2026-12-22")]
        )
        await #expect(throws: TrainingFailure.staleRevision) {
            _ = try await executor.apply(staleCard)
        }
        #expect(try await agentStore.pendingFeedbackItems().contains(where: { $0.decision == .conflictDropped }))
    }

    @Test @MainActor func scheduleOnlyWhenRequested() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let adapter = CloudAgentAdapter(
            accountKey: "qa-intent",
            journal: LocalJournal(folder: dir.appending(path: "Journal")),
            planStore: LocalPlanStore(folder: dir.appending(path: "Plans")),
            nutritionStore: LocalNutritionStore(folder: dir.appending(path: "Nutrition")),
            store: LocalAgentStore(folder: dir.appending(path: "Agent"), accountKey: "qa-intent"),
            transport: OfflineAgentTransport()
        )
        let chat = MochiConversation(folder: dir, agent: adapter)
        func ask(_ question: String) async throws {
            chat.send(question)
            for _ in 0..<200 {
                if !chat.busy { break }
                try await Task.sleep(for: .milliseconds(10))
            }
            try #require(!chat.busy)
        }
        for question in ["周一练胸、周三练背合理吗？", "不要排表，只想知道日历在哪", "我的下周计划是什么？",
                         "请问本周的训练安排是什么？", "帮我安排下周的会议"] {
            try await ask(question)
            #expect(chat.pendingCards.isEmpty)
        }
        try await ask("帮我把周一练胸排进日历")
        let original = try #require(chat.messages.last)
        try await ask("怎么查看日历？")
        let followUp = try #require(chat.messages.last)
        #expect(chat.pendingCards.count == 1)
        #expect(chat.cards(for: original).map(\.kind) == [.calendarPlan])
        #expect(chat.cards(for: followUp).isEmpty)
        #expect(chat.unlinkedCards.isEmpty)
    }

    @Test("CloudAgentAdapter 离线兜底可一键生成 7 天日历草案并写入 LocalPlanStore")
    func testOfflineCalendarPlanFallback() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let journal = LocalJournal(folder: dir.appending(path: "Journal"))
        let planStore = LocalPlanStore(folder: dir.appending(path: "Plans"))
        let nutritionStore = LocalNutritionStore(folder: dir.appending(path: "Nutrition"))
        let agentStore = LocalAgentStore(folder: dir.appending(path: "Agent"), accountKey: "acct-cal-offline")

        let adapter = CloudAgentAdapter(
            accountKey: "acct-cal-offline",
            journal: journal,
            planStore: planStore,
            nutritionStore: nutritionStore,
            store: agentStore,
            transport: OfflineAgentTransport()
        )

        var proposed: [AgentDecisionCard] = []
        let stream = await adapter.sendTurn(scene: .planCoach, prompt: "帮我把本周训练排进健康日历")
        for await event in stream {
            if case .cardProposed(let card) = event {
                proposed.append(card)
            }
        }
        let calendarCard = try #require(proposed.first(where: { $0.kind == .calendarPlan }))
        #expect(calendarCard.calendarPlans.count == 7)

        let outcome = try await adapter.applyCard(calendarCard)
        if case .appliedCalendarSchedule(let book) = outcome {
            #expect(book.plans.count == 7)
        } else {
            Issue.record("预期离线日历卡确认后返回 .appliedCalendarSchedule")
        }
    }

    @Test("AgentContextProjector 输出脱敏平台期与薄弱肌群标签、全餐次安全菜谱，且绝不泄露原始体重")
    func testContextProjectorDesensitizedPlateauWeakMusclesAndAllSlotRecipes() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let fixedNow = try #require(cal.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 10)))

        let journal = LocalJournal(folder: dir.appending(path: "Journal"))
        let planStore = LocalPlanStore(folder: dir.appending(path: "Plans"))
        let nutritionStore = LocalNutritionStore(folder: dir.appending(path: "Nutrition"))
        let bodyMetricsStore = LocalBodyMetricsStore(folder: dir.appending(path: "BodyMetrics"), now: { fixedNow })

        // 写入 14 天内 8 组胸肌训练（4 个不同训练日），腿/背为 0 组
        for i in 0..<8 {
            let day = try #require(cal.date(byAdding: .day, value: -(i % 4), to: fixedNow))
            let draft = SetDraft(
                setID: UUID(),
                sessionID: nil,
                exerciseID: "dumbbell_bench_press",
                exerciseVersion: 1,
                finishedAt: day,
                detectedReps: 10
            )
            _ = try await journal.confirm(draft, reps: 10, expectedRevision: 0)
        }

        // 写入连续横盘体重记录（71.4 kg），验证投影为 suspected_plateau 且绝不泄露 "71.4"
        for dateKey in ["2026-12-01", "2026-12-06", "2026-12-11", "2026-12-16", "2026-12-20"] {
            _ = try await bodyMetricsStore.saveWeight(71.4, for: dateKey)
        }
        try await nutritionStore.updatePreferences(DietaryPreferences(excludedAllergens: [.soy]))

        let projector = AgentContextProjector(
            journal: journal,
            planStore: planStore,
            nutritionStore: nutritionStore,
            bodyMetricsStore: bodyMetricsStore,
            now: { fixedNow }
        )
        let snapshot = try await projector.project(timeZone: TimeZone(secondsFromGMT: 0)!)
        let jsonText = String(decoding: try JSONEncoder().encode(snapshot), as: UTF8.self)

        #expect(snapshot.plateauStatus == FatLossPlateauStatus.suspectedPlateau.rawValue)
        #expect(snapshot.undertrainedZones.contains(AvatarMuscleZone.legs.rawValue))
        #expect(snapshot.undertrainedZones.contains(AvatarMuscleZone.back.rawValue))
        // 全 5 个餐次均有安全候选菜谱，且含大豆的菜谱已剔除
        #expect(snapshot.safeCandidateRecipeIDs.contains("bf_03_chicken_pumpkin_millet"))
        #expect(snapshot.safeCandidateRecipeIDs.contains("lu_01_chicken_rice_broccoli"))
        #expect(snapshot.safeCandidateRecipeIDs.contains("dn_03_steamed_chicken_yam_bokchoy"))
        #expect(!snapshot.safeCandidateRecipeIDs.contains("lu_04_tofu_edamame_quinoa"))
        // 严格验证原始体重数值绝不出现在发往云端的 JSON 中
        #expect(!jsonText.contains("71.4"))
        #expect(!jsonText.contains("weightKg"))
    }

    @Test("DecisionCardExecutor 对 mealPlan 执行全量过敏原硬过滤原子提交，并同步刷新 MealDiary UI")
    @MainActor
    func testMealPlanAllergenGuardAtomicCommitAndMealDiarySync() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let journal = LocalJournal(folder: dir.appending(path: "Journal"))
        let planStore = LocalPlanStore(folder: dir.appending(path: "Plans"))
        let nutritionStore = LocalNutritionStore(folder: dir.appending(path: "Nutrition"))
        let agentStore = LocalAgentStore(folder: dir.appending(path: "Agent"), accountKey: "acct-meal")
        try await nutritionStore.updatePreferences(DietaryPreferences(excludedAllergens: [.soy]))

        let executor = DecisionCardExecutor(
            accountKey: "acct-meal",
            planStore: planStore,
            nutritionStore: nutritionStore,
            agentStore: agentStore
        )

        let todayKey = SportDates.key(.now)

        // 1. 含大豆过敏原菜谱的混合草案必须整卡原子拒绝（不能半写入早餐）
        let unsafeCard = AgentDecisionCard(
            accountKey: "acct-meal",
            kind: .mealPlan,
            sourceMode: .cloudPersonalized,
            title: "含过敏原草案",
            rationale: "测试原子拦阻",
            mealPlans: [
                AgentMealSwapDraft(localDate: todayKey, slot: .breakfast, recipeID: "bf_03_chicken_pumpkin_millet", servings: 1.0),
                AgentMealSwapDraft(localDate: todayKey, slot: .lunch, recipeID: "lu_04_tofu_edamame_quinoa", servings: 1.0)
            ]
        )
        await #expect(throws: TrainingFailure.invalidInput) {
            _ = try await executor.apply(unsafeCard)
        }
        #expect(try await nutritionStore.plannedMeals().isEmpty)

        // 2. 合法安全三餐卡片原子写入，并实时同步至 FrontendSession.food
        let safeCard = AgentDecisionCard(
            accountKey: "acct-meal",
            kind: .mealPlan,
            sourceMode: .cloudPersonalized,
            title: "今日无豆高蛋白三餐",
            rationale: "避开大豆过敏原",
            actionLabel: "确认写入排餐",
            mealPlans: [
                AgentMealSwapDraft(localDate: todayKey, slot: .breakfast, recipeID: "bf_03_chicken_pumpkin_millet", servings: 1.0),
                AgentMealSwapDraft(localDate: todayKey, slot: .lunch, recipeID: "lu_01_chicken_rice_broccoli", servings: 1.0),
                AgentMealSwapDraft(localDate: todayKey, slot: .dinner, recipeID: "dn_03_steamed_chicken_yam_bokchoy", servings: 1.0)
            ]
        )
        let outcome = try await executor.apply(safeCard)
        guard case .appliedMealPlan(let scheduled) = outcome else {
            Issue.record("预期返回 .appliedMealPlan")
            return
        }
        #expect(scheduled.count == 3)
        await #expect(throws: TrainingFailure.staleRevision) {
            _ = try await executor.apply(safeCard)
        }
        let reopened = LocalNutritionStore(folder: dir.appending(path: "Nutrition"))
        await #expect(throws: TrainingFailure.staleRevision) {
            _ = try await reopened.scheduleAgentMeals(safeCard.mealPlans, cardID: safeCard.id)
        }
        #expect(try await reopened.plannedMeals().count == 3)

        let agent = CloudAgentAdapter(
            accountKey: "acct-meal",
            journal: journal,
            planStore: planStore,
            nutritionStore: nutritionStore,
            store: agentStore,
            transport: OfflineAgentTransport()
        )
        let session = FrontendSession(
            defaults: nil,
            personalAgent: agent,
            planStore: planStore,
            nutritionStore: nutritionStore
        )
        await session.reloadMealsFromNutritionStore()
        #expect(session.food.plans.count == 3)
        #expect(session.food.plans.contains(where: { $0.dish.id == "lu_01_chicken_rice_broccoli" }))
    }

    @Test("热量目标与餐食记录支持与 LocalNutritionStore 双向持久化恢复，且支持跨页唤起墨驰")
    @MainActor
    func testCalorieGoalAndFoodEntryTwoWaySync() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let planStore = LocalPlanStore(folder: dir.appending(path: "Plans"))
        let nutritionStore = LocalNutritionStore(folder: dir.appending(path: "Nutrition"))

        // 1. 热量目标与餐食记录写入 LocalNutritionStore 并在重建会话后恢复
        try await nutritionStore.setDailyCalorieGoal(1850)
        _ = try await nutritionStore.confirmFlexibleFoodEntry(
            id: UUID(),
            localDate: SportDates.key(.now),
            slot: .lunch,
            title: "黑椒鸡胸饭",
            recipeID: "lu_01_chicken_rice_broccoli",
            grams: 485,
            baseWeightGrams: 485,
            macros: OptionalNutritionMacros(proteinGrams: 43.6, carbsGrams: 56, fatGrams: 11.2, kcal: 499),
            photoDataList: [],
            expectedRevision: 0
        )

        let restored = FrontendSession(defaults: nil, planStore: planStore, nutritionStore: nutritionStore)
        await restored.reloadMealsFromNutritionStore()
        #expect(restored.food.goal == 1850)
        #expect(restored.food.records.count == 1)
        #expect(restored.food.records.first?.title == "黑椒鸡胸饭")

        // 2. 跨页 askMochi 触发 openRequested 供 PhoneRoot 自动切回首页并拉起聊天窗
        restored.conversation.askMochi("帮我分析减脂平台期")
        #expect(restored.conversation.openRequested == true)
    }

    @Test("按星期几解析肌群写入日历、饮食摄入早中晚餐营养推荐与健康趋势平台期曲线")
    @MainActor
    func testWeekdayMuscleCalendarAIMealRecommendationAndPlateauCurve() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let sunday = try #require(cal.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 10)))

        let journal = LocalJournal(folder: dir.appending(path: "Journal"))
        let planStore = LocalPlanStore(folder: dir.appending(path: "Plans"))
        let nutritionStore = LocalNutritionStore(folder: dir.appending(path: "Nutrition"))
        let agentStore = LocalAgentStore(folder: dir.appending(path: "Agent"), accountKey: "acct-wd")
        let agent = CloudAgentAdapter(
            accountKey: "acct-wd",
            journal: journal,
            planStore: planStore,
            nutritionStore: nutritionStore,
            store: agentStore,
            transport: OfflineAgentTransport(),
            now: { sunday }
        )

        // 1. 按星期几对应肌群生成日历草案（2026-12-20 为周日 -> 21/28 周一胸、23/30 周三背、25/01 周五腿）
        var proposed: [AgentDecisionCard] = []
        let stream = await agent.sendTurn(scene: .planCoach, prompt: "我周一练胸，周三练背，周五练腿，帮我排进日历")
        for await event in stream {
            if case .cardProposed(let card) = event { proposed.append(card) }
        }
        let wdCard = try #require(proposed.first(where: { $0.kind == .calendarPlan }))
        #expect(wdCard.calendarPlans.count == 6)
        #expect(wdCard.calendarPlans.first(where: { $0.localDate == "2026-12-21" })?.title == "胸部训练")
        #expect(wdCard.calendarPlans.first(where: { $0.localDate == "2026-12-23" })?.title == "背部训练")
        #expect(wdCard.calendarPlans.first(where: { $0.localDate == "2026-12-25" })?.title == "腿部训练")

        // 2. 饮食摄入页早中晚餐推荐（含每餐卡路里与蛋白/碳水/脂肪）
        var diary = MealDiary(previewContent: false)
        diary.setAIRecommendedMeals(from: [
            AgentMealSwapDraft(localDate: "2026-12-20", slot: .breakfast, recipeID: "bf_03_chicken_pumpkin_millet", servings: 1.0),
            AgentMealSwapDraft(localDate: "2026-12-20", slot: .lunch, recipeID: "lu_01_chicken_rice_broccoli", servings: 1.0),
            AgentMealSwapDraft(localDate: "2026-12-20", slot: .dinner, recipeID: "dn_03_steamed_chicken_yam_bokchoy", servings: 1.0)
        ])
        let mealDay = try #require(SportDates.calendar.date(from: DateComponents(year: 2026, month: 12, day: 20)))
        let meals = diary.dailyMealRecommendations(on: mealDay)
        #expect(meals.map(\.slot) == [.breakfast, .lunch, .dinner])
        let total = Nutrients.sum(meals.map { $0.dish.base.scaled(by: Double($0.servings)) })
        #expect((total.kcal ?? 0) > 1200)
        #expect((total.protein ?? 0) > 100)

        // 3. 趋势图与智能分析使用同一条已结束于当前日期的曲线。
        let trend = FatLossTrend.imported(endingAt: "2026-12-20")
        #expect(trend.bodyMetrics.count == 28 && trend.bodyMetrics.last?.localDate == "2026-12-20")
        #expect(trend.assessment.status == .suspectedPlateau)
    }
}
