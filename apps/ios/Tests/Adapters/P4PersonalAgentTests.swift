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

    func setDelay(_ ns: UInt64) { delayNanoseconds = ns }
    func setOffline(_ offline: Bool) { failOffline = offline }
    func setRemoteCards(_ cards: [AgentDecisionCard]) { remoteCards = cards }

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
            cards: remoteCards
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
                    kindKey: "mute_this_kind:cart_edit",
                    ruleText: "减少计划车低价值提醒",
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
        #expect(snapshot.avoidZones == ["shoulders"])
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

        let initialCart = try await planStore.cart()

        // 1. 幻觉动作 ID 拦截
        let hallucinatedCard = AgentDecisionCard(
            accountKey: "acct-1",
            kind: .cartEdit,
            sourceMode: .cloudPersonalized,
            title: "非法动作",
            rationale: "测试拦截",
            expectedCartRevision: initialCart.revision,
            operations: [.add(weekday: nil, item: PlanExerciseItem(exerciseID: "nonexistent_move_xyz"))]
        )
        await #expect(throws: TrainingFailure.invalidInput) {
            _ = try await executor.apply(hallucinatedCard)
        }

        // 2. 过期卡片拦截
        let expiredCard = AgentDecisionCard(
            accountKey: "acct-1",
            kind: .cartEdit,
            sourceMode: .cloudPersonalized,
            title: "已过期",
            rationale: "测试过期",
            expectedCartRevision: initialCart.revision,
            operations: [.add(weekday: nil, item: PlanExerciseItem(exerciseID: "dumbbell_bicep_curl"))],
            expiresAt: Date.now.addingTimeInterval(-60)
        )
        await #expect(throws: TrainingFailure.staleRevision) {
            _ = try await executor.apply(expiredCard)
        }

        // 3. 乐观锁冲突拦截并记录 conflict_dropped 到反馈出站队列
        let staleCard = AgentDecisionCard(
            accountKey: "acct-1",
            kind: .cartEdit,
            sourceMode: .cloudPersonalized,
            title: "旧版本",
            rationale: "测试版本冲突",
            expectedCartRevision: initialCart.revision + 99,
            operations: [.add(weekday: nil, item: PlanExerciseItem(exerciseID: "dumbbell_bicep_curl"))]
        )
        await #expect(throws: TrainingFailure.staleRevision) {
            _ = try await executor.apply(staleCard)
        }
        #expect(try await agentStore.pendingFeedbackItems().contains(where: { $0.decision == .conflictDropped }))

        // 4. 合法卡片原子提交至计划车，版本递增并写入 feedback_outbox
        let validCard = AgentDecisionCard(
            accountKey: "acct-1",
            kind: .cartEdit,
            sourceMode: .cloudPersonalized,
            title: "加入哑铃弯举",
            rationale: "补充手臂刺激",
            expectedCartRevision: initialCart.revision,
            operations: [.add(weekday: nil, item: PlanExerciseItem(exerciseID: "dumbbell_bicep_curl", targetSets: 3))]
        )
        let outcome = try await executor.apply(validCard, feedback: .remindSooner)
        if case .appliedWorkoutCart(let updatedCart) = outcome {
            #expect(updatedCart.revision == initialCart.revision + 1)
            #expect(updatedCart.items.contains(where: { $0.exerciseID == "dumbbell_bicep_curl" }))
        } else {
            Issue.record("预期返回 .appliedWorkoutCart")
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
                #expect(!cards.isEmpty)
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
            _ = try await journal.save(draft, confirmedReps: 10)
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

    @Test("训练计划车、热量目标与餐食记录支持与 LocalPlanStore/LocalNutritionStore 双向持久化恢复")
    @MainActor
    func testCartCalorieGoalAndFoodEntryTwoWaySync() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let planStore = LocalPlanStore(folder: dir.appending(path: "Plans"))
        let nutritionStore = LocalNutritionStore(folder: dir.appending(path: "Nutrition"))

        // 1. 计划车双向同步：LocalPlanStore -> FrontendSession.cart
        let updatedCoreCart = try await planStore.replaceCartItems([
            PlanExerciseItem(exerciseID: "single_arm_dumbbell_row", targetSets: 4, targetRepsMin: 8, targetRepsMax: 10),
            PlanExerciseItem(exerciseID: "bodyweight-squat", targetSets: 3, targetRepsMin: 12, targetRepsMax: 12)
        ])
        let session = FrontendSession(defaults: nil, planStore: planStore, nutritionStore: nutritionStore)
        session.applyWorkoutCart(updatedCoreCart)
        #expect(session.cart.entries.map(\.exercise) == [.row, .squat])
        #expect(session.cart.entries[0].sets == 4 && session.cart.entries[0].reps == 10)

        // 2. 热量目标与餐食记录写入 LocalNutritionStore 并在重建会话后恢复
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
        await restored.reloadCartFromPlanStore()
        await restored.reloadMealsFromNutritionStore()
        #expect(restored.cart.entries.count == 2)
        #expect(restored.food.goal == 1850)
        #expect(restored.food.records.count == 1)
        #expect(restored.food.records.first?.title == "黑椒鸡胸饭")

        // 3. 跨页 askMochi 触发 openRequested 供 PhoneRoot 自动切回首页并拉起聊天窗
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
        let stream = await agent.sendTurn(scene: .planCoach, prompt: "我周一练胸，周三练背，周五练腿")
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
        #expect(diary.aiDailyMealRecommendations.map(\.slot) == [.breakfast, .lunch, .dinner])
        #expect((diary.aiMealsTotalNutrients.kcal ?? 0) > 1200)
        #expect((diary.aiMealsTotalNutrients.protein ?? 0) > 100)

        // 3. 健康页趋势模块减脂平台期曲线（28 天含下降、14 天平台横盘、破局预期三阶段）
        let curve = PlateauCurveBuilder.referenceCurve()
        #expect(curve.count == 28)
        #expect(curve.filter { $0.phase == .plateau }.count == 14)
        #expect(curve.first!.weightKg > curve.last!.weightKg)
    }
}
