import Foundation
import TrainingCore

/// 云端 Personal Agent 单轮响应载荷（由 `AgentRemoteTransport` 解码）。
struct AgentRemoteTurnResponse: Sendable, Equatable {
    let runID: String
    let sessionID: String
    let reply: String
    let sourceMode: AgentSourceMode
    let cards: [AgentDecisionCard]
}

/// 云端主动关怀评估响应载荷。
struct AgentRemoteProactiveResponse: Sendable, Equatable {
    let decision: ProactiveDecisionKind
    let reason: String
    let messageText: String?
    let trackedContent: String?
}

/// Personal Agent 远端传输抽象（支持 `URLSessionAgentTransport`、`OfflineAgentTransport` 与单元测试替身）。
protocol AgentRemoteTransport: Sendable {
    func sendTurn(
        sessionID: String?,
        scene: AgentScene,
        userMessage: String,
        inputKind: AgentMessageInputKind,
        context: DesensitizedAgentContext,
        idempotencyKey: String,
        timeoutSeconds: TimeInterval
    ) async throws -> AgentRemoteTurnResponse

    func cancelRun(runID: String) async

    func decideCard(
        cardID: UUID,
        decision: DecisionCardStatus,
        feedback: CardFeedbackSignal,
        idempotencyKey: String
    ) async throws

    func evaluateProactive(trigger: ProactiveTrigger) async throws -> AgentRemoteProactiveResponse
    func fetchMemory() async throws -> AgentMemorySnapshot
    func deleteMemory(targetType: String?, targetID: String?, clearAll: Bool) async throws
}

/// 默认离线传输：立即抛离线错误，触发 `CloudAgentAdapter` 自动无缝切回本机 Tier-1 规则引擎。
struct OfflineAgentTransport: AgentRemoteTransport {
    struct OfflineError: Error {}

    func sendTurn(
        sessionID: String?,
        scene: AgentScene,
        userMessage: String,
        inputKind: AgentMessageInputKind,
        context: DesensitizedAgentContext,
        idempotencyKey: String,
        timeoutSeconds: TimeInterval
    ) async throws -> AgentRemoteTurnResponse {
        throw OfflineError()
    }

    func cancelRun(runID: String) async {}

    func decideCard(
        cardID: UUID,
        decision: DecisionCardStatus,
        feedback: CardFeedbackSignal,
        idempotencyKey: String
    ) async throws {
        throw OfflineError()
    }

    func evaluateProactive(trigger: ProactiveTrigger) async throws -> AgentRemoteProactiveResponse {
        throw OfflineError()
    }

    func fetchMemory() async throws -> AgentMemorySnapshot {
        throw OfflineError()
    }

    func deleteMemory(targetType: String?, targetID: String?, clearAll: Bool) async throws {
        throw OfflineError()
    }
}

/// 对接 `services/inference` `/v1/agent/*` 的 `URLSession` 客户端（默认 4.5 s 超时 + RFC 9457 解析）。
struct URLSessionAgentTransport: AgentRemoteTransport {
    static let defaultTimeout: TimeInterval = 4.5

    enum TransportError: Error {
        case quotaExceeded
        case conflict
        case unavailable
    }

    let baseURL: URL
    let clientID: String
    let accountKey: String
    let tokenProvider: BearerTokenProvider?
    let session: URLSession

    init(
        baseURL: URL,
        clientID: String = "lymma-ios",
        accountKey: String = LocalAchievementStore.defaultAccountID,
        tokenProvider: BearerTokenProvider? = nil,
        session: URLSession = .shared
    ) {
        self.baseURL = baseURL
        self.clientID = clientID
        self.accountKey = accountKey
        self.tokenProvider = tokenProvider
        self.session = session
    }

    private struct WireOp: Decodable {
        let op: String
        let exerciseId: String?
        let targetSets: Int?
        let targetReps: Int?
        let weekday: Int?
        let reason: String?
    }

    private struct WireCalendarItem: Decodable {
        let exerciseId: String
        let targetSets: Int?
        let targetRepsMin: Int?
        let targetRepsMax: Int?
        let targetReps: Int?
    }

    private struct WireCalendarDay: Decodable {
        let localDate: String
        let title: String?
        let note: String?
        let isRestDay: Bool?
        let items: [WireCalendarItem]?
    }

    private struct WireMealPlanItem: Decodable {
        let localDate: String
        let slot: String?
        let recipeId: String?
        let recipeID: String?
        let servings: Double?
    }

    func sendTurn(
        sessionID: String?,
        scene: AgentScene,
        userMessage: String,
        inputKind: AgentMessageInputKind,
        context: DesensitizedAgentContext,
        idempotencyKey: String,
        timeoutSeconds: TimeInterval
    ) async throws -> AgentRemoteTurnResponse {
        struct WireCard: Decodable {
            let cardId: String
            let runId: String?
            let kind: String
            let title: String
            let rationale: String
            let actionLabel: String?
            let sourceMode: String?
            let operations: [WireOp]?
            let calendarPlans: [WireCalendarDay]?
            let mealPlans: [WireMealPlanItem]?
            let mealSwap: WireMealPlanItem?
            let expectedPlanRevision: Int?
            let expectedCartRevision: Int?
            let expectedCalendarRevision: Int?
            let idempotencyKey: String?
            let expiresAt: String?
        }
        struct WireRun: Decodable {
            let runId: String
        }
        struct WireResp: Decodable {
            let run: WireRun
            let sessionId: String
            let reply: String
            let sourceMode: String
            let cards: [WireCard]?
        }

        let contextDict = try encodeToJSONObject(context)
        var body: [String: Any] = [
            "scene": scene.rawValue,
            "userMessage": userMessage,
            "inputKind": inputKind.rawValue,
            "clientContext": contextDict,
            "timeBudgetMs": Int((timeoutSeconds * 1000).rounded())
        ]
        if let sessionID {
            body["sessionId"] = sessionID
        }

        let wire: WireResp = try await requestJSON(
            method: "POST",
            path: "v1/agent/turns",
            body: body,
            idempotencyKey: idempotencyKey,
            timeout: timeoutSeconds
        )

        let iso = ISO8601DateFormatter()
        let cards: [AgentDecisionCard] = (wire.cards ?? []).compactMap { wc in
            guard let uuid = UUID(uuidString: wc.cardId) else { return nil }
            let ops = Self.mapWireOperations(wc.operations ?? [])
            let calendarPlans = Self.mapWireCalendarPlans(wc.calendarPlans ?? [])
            let mealPlans = Self.mapWireMealPlans(wc.mealPlans ?? [])
            let mealSwap = wc.mealSwap.flatMap { Self.mapWireMealPlans([$0]).first } ?? mealPlans.first
            let kind = DecisionCardKind(rawValue: wc.kind) ?? .planDiff
            let fallbackActionLabel: String = switch kind {
            case .calendarPlan: "确认写入日历"
            case .mealPlan, .mealSwap: "确认写入排餐"
            default: "查看计划草案"
            }
            return AgentDecisionCard(
                id: uuid,
                accountKey: accountKey,
                runID: wc.runId,
                kind: kind,
                sourceMode: AgentSourceMode(rawValue: wc.sourceMode ?? "") ?? .cloudPersonalized,
                title: wc.title,
                rationale: wc.rationale,
                actionLabel: wc.actionLabel ?? fallbackActionLabel,
                idempotencyKey: wc.idempotencyKey ?? "card:\(wc.cardId)",
                expectedPlanRevision: wc.expectedPlanRevision,
                expectedCartRevision: wc.expectedCartRevision,
                expectedCalendarRevision: wc.expectedCalendarRevision,
                operations: ops,
                calendarPlans: calendarPlans,
                mealPlans: mealPlans,
                mealSwap: mealSwap,
                expiresAt: wc.expiresAt.flatMap { iso.date(from: $0) }
            )
        }

        return AgentRemoteTurnResponse(
            runID: wire.run.runId,
            sessionID: wire.sessionId,
            reply: wire.reply,
            sourceMode: AgentSourceMode(rawValue: wire.sourceMode) ?? .cloudPersonalized,
            cards: cards
        )
    }

    func cancelRun(runID: String) async {
        _ = try? await requestRaw(
            method: "DELETE",
            path: "v1/agent/runs/\(runID)",
            body: nil,
            idempotencyKey: nil,
            timeout: 2.0
        )
    }

    func decideCard(
        cardID: UUID,
        decision: DecisionCardStatus,
        feedback: CardFeedbackSignal,
        idempotencyKey: String
    ) async throws {
        let body: [String: Any] = [
            "decision": decision.rawValue,
            "feedbackSignal": feedback.rawValue,
            "idempotencyKey": idempotencyKey
        ]
        _ = try await requestRaw(
            method: "POST",
            path: "v1/agent/cards/\(cardID.uuidString)/decide",
            body: body,
            idempotencyKey: idempotencyKey,
            timeout: Self.defaultTimeout
        )
    }

    func evaluateProactive(trigger: ProactiveTrigger) async throws -> AgentRemoteProactiveResponse {
        struct WireTracked: Decodable { let content: String }
        struct WireResp: Decodable {
            let decision: String
            let reason: String
            let messageText: String?
            let trackedItem: WireTracked?
        }
        var body: [String: Any] = [
            "triggerKind": trigger.kind.rawValue,
            "localDate": trigger.localDate,
            "localHour": trigger.localHour,
            "userReportedDiscomfort": trigger.userReportedDiscomfort,
            "hasCompletedWorkoutToday": trigger.hasCompletedWorkoutToday,
            "isPlannedRestDay": trigger.isPlannedRestDay
        ]
        if let plannedTitle = trigger.plannedTitleToday {
            body["plannedTitleToday"] = plannedTitle
        }
        let wire: WireResp = try await requestJSON(
            method: "POST",
            path: "v1/agent/proactive/evaluate",
            body: body,
            idempotencyKey: nil,
            timeout: Self.defaultTimeout
        )
        return AgentRemoteProactiveResponse(
            decision: ProactiveDecisionKind(rawValue: wire.decision) ?? .silent,
            reason: wire.reason,
            messageText: wire.messageText,
            trackedContent: wire.trackedItem?.content
        )
    }

    func fetchMemory() async throws -> AgentMemorySnapshot {
        struct WireResp: Decodable {
            let profileRevision: Int
            let profile: [String: String]
            let summaries: [MemorySummarySnapshot]
            let trackingItems: [TrackingItemSnapshot]
            let learnedRules: [LearnedRuleSnapshot]
        }
        let wire: WireResp = try await requestJSON(
            method: "GET",
            path: "v1/agent/memory",
            body: nil,
            idempotencyKey: nil,
            timeout: Self.defaultTimeout
        )
        return AgentMemorySnapshot(
            profileRevision: wire.profileRevision,
            profileSummary: wire.profile,
            summaries: wire.summaries,
            trackingItems: wire.trackingItems,
            learnedRules: wire.learnedRules
        )
    }

    func deleteMemory(targetType: String?, targetID: String?, clearAll: Bool) async throws {
        var body: [String: Any] = ["clearAll": clearAll]
        if let targetType { body["targetType"] = targetType }
        if let targetID { body["targetId"] = targetID }
        _ = try await requestRaw(
            method: "DELETE",
            path: "v1/agent/memory",
            body: body,
            idempotencyKey: nil,
            timeout: Self.defaultTimeout
        )
    }

    // MARK: - Helpers

    private static func mapWireOperations(_ wireOps: [WireOp]) -> [PlanOperation] {
        var result: [PlanOperation] = []
        for item in wireOps {
            let weekday = item.weekday.flatMap(PlanWeekday.init(rawValue:))
            switch item.op {
            case "add":
                if let eid = item.exerciseId, FreeExerciseCatalog.supportsForJournal(eid) {
                    let reps = max(1, min(100, item.targetReps ?? 10))
                    let sets = max(1, min(10, item.targetSets ?? 3))
                    result.append(
                        .add(
                            weekday: weekday,
                            item: PlanExerciseItem(
                                exerciseID: eid,
                                targetSets: sets,
                                targetRepsMin: max(1, reps - 2),
                                targetRepsMax: reps
                            )
                        )
                    )
                }
            case "remove":
                if let eid = item.exerciseId, FreeExerciseCatalog.supportsForJournal(eid) {
                    result.append(.remove(weekday: weekday, exerciseID: eid))
                }
            case "update_target":
                if let eid = item.exerciseId, FreeExerciseCatalog.supportsForJournal(eid) {
                    result.append(
                        .updateTarget(
                            weekday: weekday,
                            exerciseID: eid,
                            targetSets: item.targetSets,
                            targetRepsMin: item.targetReps.map { max(1, $0 - 2) },
                            targetRepsMax: item.targetReps,
                            targetLoadValue: nil
                        )
                    )
                }
            case "set_rest_day":
                if let weekday {
                    result.append(.setRestDay(weekday: weekday, isRestDay: true))
                }
            default:
                break
            }
        }
        return result
    }

    private static func mapWireMealPlans(_ wireMeals: [WireMealPlanItem]) -> [AgentMealSwapDraft] {
        var result: [AgentMealSwapDraft] = []
        for raw in wireMeals {
            let rid = (raw.recipeId ?? raw.recipeID ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rid.isEmpty,
                  CalendarDayPlan.isValidLocalDateKey(raw.localDate),
                  let recipe = RecipeSeedCatalog.recipe(for: rid) else { continue }
            let slot = Self.parseMealSlot(raw.slot) ?? recipe.slot
            let servings = max(0.5, min(5.0, raw.servings ?? 1.0))
            result.append(
                AgentMealSwapDraft(
                    localDate: raw.localDate,
                    slot: slot,
                    recipeID: rid,
                    servings: servings
                )
            )
        }
        return result
    }

    private static func parseMealSlot(_ raw: String?) -> TrainingCore.MealSlot? {
        guard let raw else { return nil }
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "breakfast", "bf": return .breakfast
        case "lunch", "lu": return .lunch
        case "afternoon_refuel", "ar", "snack": return .afternoonRefuel
        case "dinner", "dn": return .dinner
        case "late_light_snack", "ls", "late": return .lateLightSnack
        default: return nil
        }
    }

    private static func mapWireCalendarPlans(_ wireDays: [WireCalendarDay]) -> [CalendarDayPlan] {
        var result: [CalendarDayPlan] = []
        for day in wireDays {
            let isRest = day.isRestDay ?? false
            let items: [PlanExerciseItem] = isRest ? [] : (day.items ?? []).compactMap { raw in
                guard FreeExerciseCatalog.supportsForJournal(raw.exerciseId) else { return nil }
                let sets = max(1, min(WorkoutPlanEngine.maxSafeSetsPerExercise, raw.targetSets ?? 3))
                let repsMax = max(1, min(100, raw.targetRepsMax ?? raw.targetReps ?? 10))
                let repsMin = max(1, min(repsMax, raw.targetRepsMin ?? max(1, repsMax - 2)))
                return PlanExerciseItem(
                    exerciseID: raw.exerciseId,
                    targetSets: sets,
                    targetRepsMin: repsMin,
                    targetRepsMax: repsMax
                )
            }
            let draft = CalendarDayPlan(
                localDate: day.localDate,
                title: day.title ?? "",
                note: day.note ?? "",
                items: items,
                isRestDay: isRest
            )
            if let clean = draft.normalized() {
                result.append(clean)
            }
        }
        return result
    }

    private static func mapWireMealPlans(_ wireMeals: [WireMealPlanItem]) -> [AgentMealSwapDraft] {
        var result: [AgentMealSwapDraft] = []
        for raw in wireMeals {
            let rid = (raw.recipeId ?? raw.recipeID ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rid.isEmpty,
                  CalendarDayPlan.isValidLocalDateKey(raw.localDate),
                  let recipe = RecipeSeedCatalog.recipe(for: rid) else { continue }
            let slot = Self.parseMealSlot(raw.slot) ?? recipe.slot
            let servings = max(0.5, min(5.0, raw.servings ?? 1.0))
            result.append(
                AgentMealSwapDraft(
                    localDate: raw.localDate,
                    slot: slot,
                    recipeID: rid,
                    servings: servings
                )
            )
        }
        return result
    }

    private static func parseMealSlot(_ raw: String?) -> TrainingCore.MealSlot? {
        guard let raw else { return nil }
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "breakfast", "bf": return .breakfast
        case "lunch", "lu": return .lunch
        case "afternoon_refuel", "ar", "snack": return .afternoonRefuel
        case "dinner", "dn": return .dinner
        case "late_light_snack", "ls", "late": return .lateLightSnack
        default: return nil
        }
    }

    private func encodeToJSONObject<T: Encodable>(_ value: T) throws -> Any {
        let data = try JSONEncoder().encode(value)
        return try JSONSerialization.jsonObject(with: data)
    }

    private func requestJSON<T: Decodable>(
        method: String,
        path: String,
        body: [String: Any]?,
        idempotencyKey: String?,
        timeout: TimeInterval
    ) async throws -> T {
        let data = try await requestRaw(
            method: method,
            path: path,
            body: body,
            idempotencyKey: idempotencyKey,
            timeout: timeout
        )
        return try JSONDecoder().decode(T.self, from: data)
    }

    private func requestRaw(
        method: String,
        path: String,
        body: [String: Any]?,
        idempotencyKey: String?,
        timeout: TimeInterval
    ) async throws -> Data {
        let url = baseURL.appending(path: path)
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = timeout
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue(clientID, forHTTPHeaderField: "X-Lymma-Client-Id")
        req.setValue(accountKey, forHTTPHeaderField: "X-Lymma-Subject-Id")
        if let idempotencyKey {
            req.setValue(idempotencyKey, forHTTPHeaderField: "Idempotency-Key")
        }
        if let token = await tokenProvider?(), !token.isEmpty {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw TransportError.unavailable
        }
        if http.statusCode == 429 { throw TransportError.quotaExceeded }
        if http.statusCode == 409 { throw TransportError.conflict }
        guard (200...299).contains(http.statusCode) else {
            throw TransportError.unavailable
        }
        return data
    }
}

/// iPhone 端 Personal Agent 统一协调适配器（实现 `PhonePersonalAgent`）。
///
/// 工程保证：
/// - 每次发消息先落盘单账号对话与脱敏投影，严禁发送隐私黑名单字段；
/// - 严格执行 `4.5 s` 单调时钟超时预算与 `turnGeneration` 迟到丢弃，取消或切页绝不覆写状态；
/// - 断网、超时、429 限额或未配置云端时，自动触发本机 Tier-1 `PlanAdvisorEngine` 无缝降级兜底；
/// - 决策卡采纳/忽略均经 `DecisionCardExecutor` 端侧硬校验与事务提交，并自动异步重放 `feedback_outbox.json`。
actor CloudAgentAdapter: PhonePersonalAgent {
    static let defaultTimeoutSeconds: TimeInterval = 4.5

    private let accountKey: String
    private let projector: AgentContextProjector
    private let store: LocalAgentStore
    private let executor: DecisionCardExecutor
    private let planStore: any PhonePlanStore
    private let nutritionStore: any PhoneNutritionStore
    private let transport: any AgentRemoteTransport
    private let timeoutSeconds: TimeInterval
    private let now: @Sendable () -> Date

    private var turnGeneration: UInt64 = 0
    private var activeTask: Task<Void, Never>?
    private var activeRemoteRunID: String?

    init(
        accountKey: String = LocalAchievementStore.defaultAccountID,
        journal: any PhoneJournal,
        planStore: any PhonePlanStore,
        nutritionStore: any PhoneNutritionStore,
        bodyMetricsStore: (any PhoneBodyMetricsStore)? = nil,
        store: LocalAgentStore,
        transport: any AgentRemoteTransport = OfflineAgentTransport(),
        timeoutSeconds: TimeInterval = CloudAgentAdapter.defaultTimeoutSeconds,
        now: @escaping @Sendable () -> Date = { .now }
    ) {
        self.accountKey = accountKey
        self.planStore = planStore
        self.nutritionStore = nutritionStore
        self.store = store
        self.projector = AgentContextProjector(
            journal: journal,
            planStore: planStore,
            nutritionStore: nutritionStore,
            bodyMetricsStore: bodyMetricsStore,
            now: now
        )
        self.executor = DecisionCardExecutor(
            accountKey: accountKey,
            planStore: planStore,
            nutritionStore: nutritionStore,
            agentStore: store,
            now: now
        )
        self.transport = transport
        self.timeoutSeconds = max(0.2, timeoutSeconds)
        self.now = now
    }

    // MARK: - Conversation & Daily Brief Schedule

    func conversationHistory() async throws(TrainingFailure) -> [AgentSessionMessage] {
        try await store.messages()
    }

    func unreadCount() async throws(TrainingFailure) -> Int {
        try await store.unreadCount()
    }

    func markMessagesRead(upTo messageID: UUID) async throws(TrainingFailure) {
        try await store.markRead(upTo: messageID)
    }

    func draftText() async throws(TrainingFailure) -> String {
        try await store.draftText()
    }

    func saveDraftText(_ text: String) async throws(TrainingFailure) {
        try await store.saveDraftText(text)
    }

    func clearConversation() async throws(TrainingFailure) {
        await cancelActiveTurn()
        try await store.clearConversation()
    }

    func dailyBriefSchedule() async throws(TrainingFailure) -> DailyBriefSchedule {
        try await store.dailyBriefSchedule()
    }

    func saveDailyBriefSchedule(_ schedule: DailyBriefSchedule) async throws(TrainingFailure) {
        try await store.saveDailyBriefSchedule(schedule)
    }

    // MARK: - Multi-Turn Send with 4.5s Monotonic Timeout & Tier-1 Fallback

    func sendTurn(
        scene: AgentScene,
        prompt: String,
        inputKind: AgentMessageInputKind = .text,
        idempotencyKey: String = UUID().uuidString
    ) async -> AsyncStream<AgentTurnEvent> {
        await cancelActiveTurn()
        turnGeneration &+= 1
        let generation = turnGeneration
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)

        let (stream, continuation) = AsyncStream<AgentTurnEvent>.makeStream(bufferingPolicy: .unbounded)

        guard !trimmed.isEmpty else {
            let emptyReply = AgentSessionMessage(
                idempotencyKey: "assistant:empty:\(idempotencyKey)",
                role: .assistant,
                scene: scene,
                text: "请先输入或说出你的训练问题。",
                status: .failed,
                sourceMode: .localTier1,
                createdAt: now(),
                isRead: false
            )
            continuation.yield(.degraded(reason: "empty_prompt", fallbackMessage: emptyReply, fallbackCards: []))
            continuation.finish()
            return stream
        }

        activeTask = Task { [weak self] in
            guard let self else {
                continuation.finish()
                return
            }
            await self.runTurnPipeline(
                generation: generation,
                scene: scene,
                prompt: trimmed,
                inputKind: inputKind,
                idempotencyKey: idempotencyKey,
                continuation: continuation
            )
            continuation.finish()
        }

        return stream
    }

    func cancelActiveTurn() async {
        turnGeneration &+= 1
        activeTask?.cancel()
        activeTask = nil
        if let runID = activeRemoteRunID {
            activeRemoteRunID = nil
            await transport.cancelRun(runID: runID)
        }
    }

    // MARK: - Proactive Evaluation

    func evaluateProactive(trigger: ProactiveTrigger) async throws(TrainingFailure) -> ProactiveEvaluationOutcome {
        // 1. 本地先做不适自评、静默时段与单日去重保护（零网络也可守住红线）
        if trigger.userReportedDiscomfort {
            return ProactiveEvaluationOutcome(decision: .silent, reason: "user_reported_discomfort", message: nil, card: nil, trackedContent: nil)
        }
        if trigger.localHour >= 22 || trigger.localHour < 8 {
            return ProactiveEvaluationOutcome(
                decision: .track,
                reason: "quiet_hours_deferred",
                message: nil,
                card: nil,
                trackedContent: "静默时段暂缓提醒，将在 08:00 后跟进"
            )
        }
        if try await store.hasDeliveredDailyBrief(on: trigger.localDate) {
            return ProactiveEvaluationOutcome(decision: .silent, reason: "already_delivered_today", message: nil, card: nil, trackedContent: nil)
        }

        // 2. 尝试云端评估，离线时平滑回退到本机确定性每日留言
        var decision: ProactiveDecisionKind = .notify
        var reason = "local_daily_brief"
        var text: String?
        var trackedContent: String?

        if let remote = try? await transport.evaluateProactive(trigger: trigger) {
            decision = remote.decision
            reason = remote.reason
            text = remote.messageText
            trackedContent = remote.trackedContent
        } else {
            text = Self.localDailyBriefText(for: trigger)
        }

        guard decision == .notify, let briefText = text, !briefText.isEmpty else {
            return ProactiveEvaluationOutcome(decision: decision, reason: reason, message: nil, card: nil, trackedContent: trackedContent)
        }

        let msg = AgentSessionMessage(
            idempotencyKey: "proactive:\(trigger.kind.rawValue):\(trigger.localDate)",
            role: .proactive,
            inputKind: .systemBrief,
            scene: .general,
            text: briefText,
            status: .delivered,
            sourceMode: reason == "local_daily_brief" ? .localTier1 : .cloudPersonalized,
            createdAt: now(),
            isRead: false
        )
        let saved = try await store.appendMessage(msg)
        try await store.markDailyBriefDelivered(localDate: trigger.localDate)
        return ProactiveEvaluationOutcome(decision: .notify, reason: reason, message: saved, card: nil, trackedContent: nil)
    }

    // MARK: - Cards & Feedback Outbox

    func pendingCards() async throws(TrainingFailure) -> [AgentDecisionCard] {
        try await store.pendingCards(now: now())
    }

    func applyCard(
        _ card: AgentDecisionCard,
        feedback: CardFeedbackSignal = .none
    ) async throws(TrainingFailure) -> DecisionCardApplyOutcome {
        let outcome = try await executor.apply(card, feedback: feedback)
        _ = await flushPendingFeedback()
        return outcome
    }

    func dismissCard(
        _ card: AgentDecisionCard,
        feedback: CardFeedbackSignal = .notNeeded
    ) async throws(TrainingFailure) {
        try await executor.dismiss(card, feedback: feedback)
        _ = await flushPendingFeedback()
    }

    @discardableResult
    func flushPendingFeedback() async -> Int {
        guard let items = try? await store.pendingFeedbackItems(), !items.isEmpty else {
            return 0
        }
        var flushed = 0
        for item in items {
            do {
                try await transport.decideCard(
                    cardID: item.cardID,
                    decision: item.decision,
                    feedback: item.feedback,
                    idempotencyKey: item.idempotencyKey
                )
                try? await store.removeFeedback(id: item.id)
                flushed += 1
            } catch {
                // 离线保留在 feedback_outbox.json，待下次网络恢复重放
                continue
            }
        }
        return flushed
    }

    // MARK: - Transparent Memory Management

    func memorySnapshot() async throws(TrainingFailure) -> AgentMemorySnapshot {
        if let remote = try? await transport.fetchMemory() {
            try? await store.saveLearnedRulesMirror(remote.learnedRules)
            return remote
        }
        let localRules = try await store.learnedRulesMirror()
        return AgentMemorySnapshot(
            profileRevision: 0,
            profileSummary: [:],
            summaries: [],
            trackingItems: [],
            learnedRules: localRules
        )
    }

    func deleteMemoryEntry(targetType: String, targetID: String) async throws(TrainingFailure) {
        do {
            try await transport.deleteMemory(targetType: targetType, targetID: targetID, clearAll: false)
        } catch {
            throw .unavailable
        }
        if targetType == "rule" {
            let remaining = (try? await store.learnedRulesMirror())?.filter { $0.id != targetID } ?? []
            try? await store.saveLearnedRulesMirror(remaining)
        }
    }

    func clearCloudMemory() async throws(TrainingFailure) {
        do {
            try await transport.deleteMemory(targetType: nil, targetID: nil, clearAll: true)
        } catch {
            throw .unavailable
        }
        try? await store.saveLearnedRulesMirror([])
    }

    // MARK: - Private Pipeline

    private func runTurnPipeline(
        generation: UInt64,
        scene: AgentScene,
        prompt: String,
        inputKind: AgentMessageInputKind,
        idempotencyKey: String,
        continuation: AsyncStream<AgentTurnEvent>.Continuation
    ) async {
        let userMsg = AgentSessionMessage(
            idempotencyKey: "user:\(idempotencyKey)",
            role: .user,
            inputKind: inputKind,
            scene: scene,
            text: prompt,
            status: .delivered,
            createdAt: now(),
            isRead: true
        )
        _ = try? await store.appendMessage(userMsg)

        continuation.yield(.phase(code: "projecting_context"))
        guard let context = try? await projector.project() else {
            let fallback = AgentSessionMessage(
                idempotencyKey: "assistant:err:\(idempotencyKey)",
                role: .assistant,
                scene: scene,
                text: "暂时无法读取本机训练背景，你可以稍后重试。",
                status: .failed,
                sourceMode: .localTier1,
                createdAt: now(),
                isRead: false
            )
            continuation.yield(.degraded(reason: "context_unavailable", fallbackMessage: fallback, fallbackCards: []))
            return
        }

        guard generation == turnGeneration, !Task.isCancelled else { return }
        continuation.yield(.phase(code: "retrieving_memory"))
        continuation.yield(.phase(code: "reasoning"))

        let existingSessionID = try? await store.sessionID()
        let timeoutNs = UInt64(timeoutSeconds * 1_000_000_000)

        let remoteResult: AgentRemoteTurnResponse? = await withTaskGroup(of: AgentRemoteTurnResponse?.self) { group in
            group.addTask { [transport, timeoutSeconds] in
                try? await transport.sendTurn(
                    sessionID: existingSessionID,
                    scene: scene,
                    userMessage: prompt,
                    inputKind: inputKind,
                    context: context,
                    idempotencyKey: idempotencyKey,
                    timeoutSeconds: timeoutSeconds
                )
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: timeoutNs)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }

        // 防止迟到响应覆写新轮次或已取消对话
        guard generation == turnGeneration, !Task.isCancelled else { return }

        if let remote = remoteResult {
            activeRemoteRunID = nil
            try? await store.saveSessionID(remote.sessionID)
            continuation.yield(.phase(code: "validating_card"))

            var persistedCards: [AgentDecisionCard] = []
            for card in remote.cards {
                // 端侧二次校验动作库，屏蔽越界卡片
                if card.kind == .planDiff || card.kind == .cartEdit || card.kind == .deloadSuggestion {
                    guard (try? WorkoutPlanEngine.validate(card.operations)) != nil else { continue }
                } else if card.kind == .calendarPlan {
                    guard !card.calendarPlans.isEmpty,
                          card.calendarPlans.allSatisfy({ day in
                              guard let clean = day.normalized() else { return false }
                              if clean.isRestDay || clean.items.isEmpty { return true }
                              return (try? WorkoutPlanEngine.validate(clean.items.map { .add(weekday: nil, item: $0) })) != nil
                          }) else { continue }
                } else if card.kind == .mealPlan || card.kind == .mealSwap {
                    let drafts = card.mealPlans.isEmpty ? (card.mealSwap.map { [$0] } ?? []) : card.mealPlans
                    guard !drafts.isEmpty else { continue }
                    let safeSet = Set(context.safeCandidateRecipeIDs)
                    guard drafts.allSatisfy({ draft in
                        CalendarDayPlan.isValidLocalDateKey(draft.localDate)
                            && safeSet.contains(draft.recipeID)
                            && draft.servings >= 0.5 && draft.servings <= 5.0
                    }) else { continue }
                }
                try? await store.upsertCard(card)
                persistedCards.append(card)
                continuation.yield(.cardProposed(card))
            }

            continuation.yield(.textDelta(remote.reply))
            let replyMsg = AgentSessionMessage(
                idempotencyKey: "assistant:\(idempotencyKey)",
                role: .assistant,
                scene: scene,
                text: remote.reply,
                status: .delivered,
                sourceMode: remote.sourceMode,
                cardIDs: persistedCards.map(\.id),
                createdAt: now(),
                isRead: false
            )
            let savedMsg = (try? await store.appendMessage(replyMsg)) ?? replyMsg
            continuation.yield(.completed(mode: remote.sourceMode, message: savedMsg))
            return
        }

        // 断网 / 4.5 s 超时 / 服务端降级：无缝切回本机 Tier-1 规则引擎
        let (fallbackText, fallbackCards) = await buildLocalTier1Fallback(
            scene: scene,
            prompt: prompt,
            context: context,
            idempotencyKey: idempotencyKey
        )
        for card in fallbackCards {
            try? await store.upsertCard(card)
            continuation.yield(.cardProposed(card))
        }
        continuation.yield(.textDelta(fallbackText))
        let fallbackMsg = AgentSessionMessage(
            idempotencyKey: "assistant:fallback:\(idempotencyKey)",
            role: .assistant,
            scene: scene,
            text: fallbackText,
            status: .delivered,
            sourceMode: .localTier1,
            cardIDs: fallbackCards.map(\.id),
            createdAt: now(),
            isRead: false
        )
        let savedFallback = (try? await store.appendMessage(fallbackMsg)) ?? fallbackMsg
        continuation.yield(.degraded(reason: "offline_or_timeout_fallback", fallbackMessage: savedFallback, fallbackCards: fallbackCards))
    }

    private func buildLocalTier1Fallback(
        scene: AgentScene,
        prompt: String,
        context: DesensitizedAgentContext,
        idempotencyKey: String
    ) async -> (String, [AgentDecisionCard]) {
        let expiry = now().addingTimeInterval(24 * 3600)
        if Self.wantsPlateauAnalysis(prompt) {
            let status = FatLossPlateauStatus(rawValue: context.plateauStatus) ?? .insufficientData
            let band = CalorieBalanceBand(rawValue: context.calorieBalanceBand) ?? .unknown
            let mealCard = await buildOfflineMealPlanCard(
                localDate: context.localDate,
                goal: .fatLoss,
                context: context,
                idempotencyKey: idempotencyKey,
                expiry: expiry
            )
            let reply: String
            switch status {
            case .suspectedPlateau:
                let bandTip = (band == .nearMaintenance || band == .surplus)
                    ? "近期摄入接近维持热量，建议核对烹调用油与主食份量微调约 150–250 大卡。"
                    : "当前已维持温和缺口，建议每天增加 2000 步日常非运动消耗并调整力量动作刺激。"
                reply = "本机近 28 天体征分析显示你疑似进入减脂平台期。\(bandTip) 已为你备好高蛋白低脂三餐草案，确认后即可同步到一周排餐。"
            case .progressing:
                reply = "本机趋势显示你近两周仍在稳步推进，尚未陷入平台期，保持高蛋白饮食与规律力量训练即可。"
            case .rebounding:
                reply = "近期体征均值略有回升波动，常见于高盐外食储水或隐形热量。建议连续 7 天清晰记餐并优先采用高蛋白简洁三餐。"
            case .insufficientData:
                reply = "近 28 天体重/体脂记录还不足以判断是否进入平台期（建议至少记录 4 天以上晨重）。先稳住高蛋白三餐与每周训练频率。"
            }
            return (reply, mealCard.map { [$0] } ?? [])
        }

        if Self.wantsWeakMuscleAnalysis(prompt) {
            let weakZones = context.undertrainedZones.compactMap(AvatarMuscleZone.init(rawValue:))
            if !weakZones.isEmpty {
                let labels = weakZones.prefix(3).map(MuscleZoneSetCount.label(for:)).joined(separator: "、")
                let ops = weakZones.prefix(2).compactMap(Self.suggestedOperation(forWeakZone:))
                var weakCards: [AgentDecisionCard] = []
                if !ops.isEmpty {
                    weakCards.append(
                        AgentDecisionCard(
                            accountKey: accountKey,
                            kind: .cartEdit,
                            sourceMode: .localTier1,
                            title: "薄弱肌群补强草案（\(labels)）",
                            rationale: "根据近 30 天各部位累计组数分布，为练得最少的「\(labels)」补充针对性动作。",
                            actionLabel: "确认加入计划车",
                            idempotencyKey: "tier1:\(idempotencyKey):weak",
                            expectedPlanRevision: context.weeklyPlanRevision,
                            expectedCartRevision: context.cartRevision,
                            operations: ops,
                            createdAt: now(),
                            expiresAt: expiry
                        )
                    )
                }
                return ("根据近 30 天肌群组数分布，你目前相对薄弱的部位是「\(labels)」。点击下方卡片可直接把补强动作加入计划车。", weakCards)
            }
            return ("近 30 天各主要肌群分布整体均衡，或有效训练组数仍在积累中，继续保持推、拉、腿均衡安排即可。", [])
        }

        if scene == .nutrition || Self.wantsMealPlan(prompt) {
            let goal: FitnessGoal = prompt.contains("减脂") ? .fatLoss : (prompt.contains("增肌") ? .muscleGain : context.goal)
            if let mealCard = await buildOfflineMealPlanCard(
                localDate: context.localDate,
                goal: goal,
                context: context,
                idempotencyKey: idempotencyKey,
                expiry: expiry
            ) {
                return ("已避开你的排除过敏原，为你定制好今日高蛋白健康餐。点击下方卡片确认后，会立即同步到一周排餐与采购清单。", [mealCard])
            }
            return ("当前饮食筛选条件较严格，暂未找到同时匹配的安全菜谱。可在「饮食筛选」调整后再让我排餐。", [])
        }

        let weekdayMap = Self.parseWeekdayMuscleSchedule(from: prompt)
        if !weekdayMap.isEmpty {
            let mappedDays = Self.buildWeekdayMuscleCalendar(
                startLocalDate: context.localDate,
                weekdayMap: weekdayMap
            )
            if !mappedDays.isEmpty {
                let summary = weekdayMap.keys.sorted().compactMap { wd -> String? in
                    guard let focus = weekdayMap[wd] else { return nil }
                    return "\(Self.weekdayName(wd))\(focus.title)"
                }.joined(separator: "、")
                let card = AgentDecisionCard(
                    accountKey: accountKey,
                    kind: .calendarPlan,
                    sourceMode: .localTier1,
                    title: "按星期肌群排课草案",
                    rationale: "已按「\(summary)」映射到未来两周对应星期几，确认后立即写入健康日历。",
                    actionLabel: "确认写入日历",
                    idempotencyKey: "tier1:\(idempotencyKey):weekday_calendar",
                    expectedPlanRevision: context.weeklyPlanRevision,
                    expectedCartRevision: context.cartRevision,
                    expectedCalendarRevision: context.calendarScheduleRevision,
                    calendarPlans: mappedDays,
                    createdAt: now(),
                    expiresAt: expiry
                )
                return ("好，我已识别你的按星期肌群计划（\(summary)）。点击下方卡片确认后，会按对应星期几写入健康页日历。", [card])
            }
        }

        if Self.wantsCalendarSchedule(prompt) {
            let weekDates = Self.upcomingSevenLocalDates(from: context.localDate)
            let goals = (try? await planStore.trainingGoals()) ?? TrainingGoalsRecord(
                dailyActiveKcalGoal: 500,
                weeklyDaysGoal: max(2, min(6, context.daysPerWeek)),
                splitCycle: TrainingSplitKind.three.stages
            )
            if let proposed = try? WorkoutPlanEngine.proposeCalendarWeek(
                weekDates: weekDates,
                goals: goals,
                startingFocus: nil
            ), !proposed.isEmpty {
                let calendarCard = AgentDecisionCard(
                    accountKey: accountKey,
                    kind: .calendarPlan,
                    sourceMode: .localTier1,
                    title: "未来 7 天健康日历排期草案",
                    rationale: "离线规则引擎按你的每周 \(goals.weeklyDaysGoal) 练目标生成的 7 日分化排课，确认后立即写入并同步健康日历。",
                    actionLabel: "确认写入日历",
                    idempotencyKey: "tier1:\(idempotencyKey):calendar",
                    expectedPlanRevision: context.weeklyPlanRevision,
                    expectedCartRevision: context.cartRevision,
                    expectedCalendarRevision: context.calendarScheduleRevision,
                    calendarPlans: proposed,
                    createdAt: now(),
                    expiresAt: expiry
                )
                return ("已由本机规则引擎为你排好未来 7 天训练日历。点击下方卡片确认后，会立即同步到健康日历。", [calendarCard])
            }
        }

        let highLoadZones = Set(context.highLoadZones48h.compactMap(AvatarMuscleZone.init(rawValue:)))
        let suggestions = (try? await planStore.inspectCurrentCart(
            highLoadZones48h: highLoadZones,
            unavailableEquipment: []
        )) ?? []

        var cards: [AgentDecisionCard] = suggestions.enumerated().map { idx, item in
            AgentDecisionCard(
                accountKey: accountKey,
                kind: .cartEdit,
                sourceMode: .localTier1,
                title: item.title,
                rationale: item.rationale,
                actionLabel: item.actionLabel,
                idempotencyKey: "tier1:\(idempotencyKey):\(idx)",
                expectedPlanRevision: context.weeklyPlanRevision,
                expectedCartRevision: context.cartRevision,
                operations: item.operations,
                createdAt: now(),
                expiresAt: expiry
            )
        }

        if cards.isEmpty && scene == .planCoach {
            let op: PlanOperation = .add(
                weekday: nil,
                item: PlanExerciseItem(
                    exerciseID: "single_arm_dumbbell_row",
                    targetSets: 3,
                    targetRepsMin: 8,
                    targetRepsMax: 12
                )
            )
            cards.append(
                AgentDecisionCard(
                    accountKey: accountKey,
                    kind: .cartEdit,
                    sourceMode: .localTier1,
                    title: "本机建议：补充单臂哑铃划船",
                    rationale: "当前离线或云端响应超时，已由本机规则引擎为你生成可确认的平衡训练草案。",
                    actionLabel: "确认加入计划车",
                    idempotencyKey: "tier1:\(idempotencyKey):default",
                    expectedPlanRevision: context.weeklyPlanRevision,
                    expectedCartRevision: context.cartRevision,
                    operations: [op],
                    createdAt: now(),
                    expiresAt: expiry
                )
            )
        }

        let text = cards.isEmpty
            ? "当前处于本机离线模式，你的计划结构整体均衡。告诉我今天想练的部位或时长，我可以继续为你整理草案。"
            : "当前已切回本机规则引擎，为你整理了 \(cards.count) 项可一键确认的训练优化建议。"
        return (text, cards)
    }

    private func buildOfflineMealPlanCard(
        localDate: String,
        goal: FitnessGoal,
        context: DesensitizedAgentContext,
        idempotencyKey: String,
        expiry: Date
    ) async -> AgentDecisionCard? {
        var drafts: [AgentMealSwapDraft] = []
        let slots: [TrainingCore.MealSlot] = [.breakfast, .lunch, .dinner]
        for slot in slots {
            let candidates = (try? await nutritionStore.recommendRecipes(for: slot, goal: goal)) ?? []
            if let picked = candidates.first {
                drafts.append(
                    AgentMealSwapDraft(
                        localDate: localDate,
                        slot: slot,
                        recipeID: picked.id,
                        servings: 1.0
                    )
                )
            }
        }
        guard !drafts.isEmpty else { return nil }
        return AgentDecisionCard(
            accountKey: accountKey,
            kind: .mealPlan,
            sourceMode: .localTier1,
            title: "今日定制健康餐排餐草案",
            rationale: "严格通过本机过敏原与纯素过滤的高蛋白食谱组合，确认后同步至一周排餐与采购单。",
            actionLabel: "确认写入排餐",
            idempotencyKey: "tier1:\(idempotencyKey):meal",
            expectedPlanRevision: context.weeklyPlanRevision,
            expectedCartRevision: context.cartRevision,
            mealPlans: drafts,
            mealSwap: drafts.first,
            createdAt: now(),
            expiresAt: expiry
        )
    }

    private static func wantsMealPlan(_ prompt: String) -> Bool {
        let lowered = prompt.lowercased()
        let keywords = ["健康餐", "减脂餐", "增肌餐", "排餐", "餐单", "吃什么", "饮食计划", "换菜", "meal", "diet", "recipe"]
        return keywords.contains { lowered.contains($0) }
    }

    private static func wantsPlateauAnalysis(_ prompt: String) -> Bool {
        let lowered = prompt.lowercased()
        let keywords = ["平台期", "掉秤慢", "体重不动", "瘦不下来", "卡住", "plateau"]
        return keywords.contains { lowered.contains($0) }
    }

    private static func wantsWeakMuscleAnalysis(_ prompt: String) -> Bool {
        let lowered = prompt.lowercased()
        let keywords = ["薄弱", "练得少", "短板", "肌群均衡", "哪块", "undertrained", "weak"]
        return keywords.contains { lowered.contains($0) }
    }

    private static func suggestedOperation(forWeakZone zone: AvatarMuscleZone) -> PlanOperation? {
        let spec: (String, Int, Int) = switch zone {
        case .legs: ("bodyweight-squat", 3, 12)
        case .back: ("single_arm_dumbbell_row", 3, 10)
        case .chest: ("dumbbell_bench_press", 3, 10)
        case .shoulders: ("dumbbell_lateral_raise", 3, 12)
        case .arms: ("dumbbell_bicep_curl", 3, 12)
        case .abs: ("crunch", 3, 15)
        }
        return .add(
            weekday: nil,
            item: PlanExerciseItem(
                exerciseID: spec.0,
                targetSets: spec.1,
                targetRepsMin: max(1, spec.2 - 2),
                targetRepsMax: spec.2
            )
        )
    }

    private enum OfflineMuscleFocus {
        case chest, back, legs, shoulders, arms, abs, cardio, chestShoulders, backArms, rest

        var title: String {
            switch self {
            case .chest: "胸部训练"
            case .back: "背部训练"
            case .legs: "腿部训练"
            case .shoulders: "肩部训练"
            case .arms: "手臂训练"
            case .abs: "核心训练"
            case .cardio: "有氧燃脂"
            case .chestShoulders: "胸肩训练"
            case .backArms: "背臂训练"
            case .rest: "休息日"
            }
        }

        var items: [PlanExerciseItem] {
            let specs: [(String, Int, Int)] = switch self {
            case .chest: [("dumbbell_bench_press", 4, 10), ("push_up", 3, 12)]
            case .back: [("single_arm_dumbbell_row", 4, 10)]
            case .legs: [("bodyweight-squat", 4, 12), ("standing_calf_raise", 3, 15)]
            case .shoulders: [("dumbbell_lateral_raise", 4, 12)]
            case .arms: [("dumbbell_bicep_curl", 4, 12)]
            case .abs: [("crunch", 4, 15)]
            case .cardio: [("jumping_jack", 3, 25), ("high_knees", 3, 25)]
            case .chestShoulders: [("dumbbell_bench_press", 3, 10), ("dumbbell_lateral_raise", 3, 12), ("push_up", 3, 10)]
            case .backArms: [("single_arm_dumbbell_row", 3, 10), ("dumbbell_bicep_curl", 3, 12)]
            case .rest: []
            }
            return specs.map {
                PlanExerciseItem(exerciseID: $0.0, targetSets: $0.1, targetRepsMin: max(1, $0.2 - 2), targetRepsMax: $0.2)
            }
        }
    }

    private static func weekdayName(_ isoWeekday: Int) -> String {
        switch isoWeekday {
        case 1: "周一"
        case 2: "周二"
        case 3: "周三"
        case 4: "周四"
        case 5: "周五"
        case 6: "周六"
        default: "周日"
        }
    }

    private static func parseWeekdayMuscleSchedule(from text: String) -> [Int: OfflineMuscleFocus] {
        let pattern = "(?:星期|礼拜|周)([一二三四五六日天1-7])"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [:] }
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return [:] }

        let tokenToWeekday: [String: Int] = [
            "一": 1, "1": 1, "二": 2, "2": 2, "三": 3, "3": 3,
            "四": 4, "4": 4, "五": 5, "5": 5, "六": 6, "6": 6, "日": 7, "天": 7, "7": 7
        ]
        var result: [Int: OfflineMuscleFocus] = [:]
        for idx in matches.indices {
            let match = matches[idx]
            let token = ns.substring(with: match.range(at: 1))
            guard let wd = tokenToWeekday[token] else { continue }
            let start = match.range.location + match.range.length
            let end = idx + 1 < matches.count ? matches[idx + 1].range.location : ns.length
            let clause = ns.substring(with: NSRange(location: start, length: max(0, end - start)))
            if let focus = detectOfflineMuscleFocus(clause) {
                result[wd] = focus
            }
        }
        return result
    }

    private static func detectOfflineMuscleFocus(_ clause: String) -> OfflineMuscleFocus? {
        if clause.contains("休息") || clause.contains("恢复") { return .rest }
        let chest = clause.contains("胸")
        let shoulder = clause.contains("肩")
        let back = clause.contains("背")
        let arm = clause.contains("臂") || clause.contains("二头") || clause.contains("三头")
        let leg = clause.contains("腿") || clause.contains("下肢") || clause.contains("臀") || clause.contains("深蹲")
        let abs = clause.contains("核心") || clause.contains("腹") || clause.contains("卷腹")
        let cardio = clause.contains("有氧") || clause.contains("燃脂") || clause.contains("跳绳") || clause.contains("全身")

        if chest && shoulder { return .chestShoulders }
        if back && arm { return .backArms }
        if chest { return .chest }
        if back { return .back }
        if leg { return .legs }
        if shoulder { return .shoulders }
        if arm { return .arms }
        if abs { return .abs }
        if cardio { return .cardio }
        return nil
    }

    private static func buildWeekdayMuscleCalendar(
        startLocalDate: String,
        weekdayMap: [Int: OfflineMuscleFocus]
    ) -> [CalendarDayPlan] {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        let parts = startLocalDate.split(separator: "-")
        guard parts.count == 3,
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]),
              let start = cal.date(from: DateComponents(year: y, month: m, day: d)) else {
            return []
        }
        var plans: [CalendarDayPlan] = []
        for offset in 0..<14 {
            guard let day = cal.date(byAdding: .day, value: offset, to: start) else { continue }
            let rawWd = cal.component(.weekday, from: day)
            let isoWd = ((rawWd + 5) % 7) + 1
            guard let focus = weekdayMap[isoWd] else { continue }
            let dateKey = AgentContextProjector.localDateString(from: day, calendar: cal)
            if focus == .rest {
                plans.append(CalendarDayPlan.restDay(localDate: dateKey, note: "\(weekdayName(isoWd))休息恢复"))
            } else {
                plans.append(
                    CalendarDayPlan(
                        localDate: dateKey,
                        title: focus.title,
                        note: "按\(weekdayName(isoWd))肌群计划生成",
                        items: focus.items,
                        isRestDay: false
                    )
                )
            }
        }
        return plans
    }

    private static func wantsCalendarSchedule(_ prompt: String) -> Bool {
        let lowered = prompt.lowercased()
        let keywords = ["日历", "排期", "排课", "一周计划", "本周计划", "下周计划", "生成一周", "安排这周", "calendar", "schedule"]
        return keywords.contains { lowered.contains($0) }
    }

    private static func upcomingSevenLocalDates(from startLocalDate: String) -> [String] {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        let parts = startLocalDate.split(separator: "-")
        guard parts.count == 3,
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]),
              let start = cal.date(from: DateComponents(year: y, month: m, day: d)) else {
            return []
        }
        return (0..<7).compactMap { offset in
            cal.date(byAdding: .day, value: offset, to: start).map { date in
                AgentContextProjector.localDateString(from: date, calendar: cal)
            }
        }
    }

    private static func localDailyBriefText(for trigger: ProactiveTrigger) -> String {
        if trigger.hasCompletedWorkoutToday {
            return "今天的训练记好了。要不要趁还记得，写下哪个动作最费力？"
        }
        if trigger.isPlannedRestDay {
            return "今天是休息日。想提前看看明天的安排吗？"
        }
        if let title = trigger.plannedTitleToday, !title.isEmpty {
            return "今天有「\(title)」，准备在家练还是去健身房？"
        }
        return "今天想留多少时间活动一下？"
    }
}
