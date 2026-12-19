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
}
