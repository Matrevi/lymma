import Foundation
import TrainingCore

/// 云端 Personal Agent 单轮响应载荷（由 `AgentRemoteTransport` 解码）。
struct AgentRemoteTurnResponse: Sendable, Equatable {
    let runID: String
    let sessionID: String
    let reply: String
    let sourceMode: AgentSourceMode
    let cards: [AgentDecisionCard]
    var toolTrace: AgentToolTrace?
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
    func cancelTurn(key: String) async
    func validatePending(_ card: AgentDecisionCard) async throws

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

extension AgentRemoteTransport {
    func cancelTurn(key: String) async {}
    func validatePending(_ card: AgentDecisionCard) async throws { throw TrainingFailure.unavailable }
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
    let allowExternalModel: Bool

    init(
        baseURL: URL,
        clientID: String = "lymma-ios",
        accountKey: String = LocalAchievementStore.defaultAccountID,
        tokenProvider: BearerTokenProvider? = nil,
        session: URLSession = .shared,
        allowExternalModel: Bool = false
    ) {
        self.allowExternalModel = allowExternalModel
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
            let status: String?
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
            let expectedCalendarRevision: Int?
            let idempotencyKey: String?
            let expiresAt: String?
        }
        struct WireRun: Decodable {
            let runId: String
            let toolTrace: AgentToolTrace?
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
            "allowExternalModel": allowExternalModel,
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

        guard let source = AgentSourceMode(rawValue: wire.sourceMode), !wire.reply.isEmpty else {
            throw TransportError.unavailable
        }
        let iso = ISO8601DateFormatter()
        let cards: [AgentDecisionCard] = (wire.cards ?? []).compactMap { wc in
            guard wc.status == "pending", wc.runId == wire.run.runId,
                  let expiry = wc.expiresAt.flatMap({ iso.date(from: $0) }), expiry > .now,
                  let uuid = UUID(uuidString: wc.cardId),
                  let kind = DecisionCardKind(rawValue: wc.kind), kind != .retiredCartEdit else { return nil }
            let ops = Self.mapWireOperations(wc.operations ?? [])
            let calendarPlans = Self.mapWireCalendarPlans(wc.calendarPlans ?? [])
            let mealPlans = Self.mapWireMealPlans(wc.mealPlans ?? [])
            let mealSwap = wc.mealSwap.flatMap { Self.mapWireMealPlans([$0]).first } ?? mealPlans.first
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
                sourceMode: source,
                title: wc.title,
                rationale: wc.rationale,
                actionLabel: wc.actionLabel ?? fallbackActionLabel,
                idempotencyKey: wc.idempotencyKey ?? "card:\(wc.cardId)",
                expectedPlanRevision: wc.expectedPlanRevision,
                expectedCalendarRevision: wc.expectedCalendarRevision,
                operations: ops,
                calendarPlans: calendarPlans,
                mealPlans: mealPlans,
                mealSwap: mealSwap,
                expiresAt: expiry
            )
        }

        return AgentRemoteTurnResponse(
            runID: wire.run.runId,
            sessionID: wire.sessionId,
            reply: wire.reply,
            sourceMode: source,
            cards: cards,
            toolTrace: wire.run.toolTrace
        )
    }

    func validatePending(_ card: AgentDecisionCard) async throws {
        struct Wire: Decodable {
            struct State: Decodable {
                let cardId: UUID
                let status: String
                let runId: String
            }
            let cards: [State]
        }
        guard let runID = card.runID else { throw TrainingFailure.staleRevision }
        let check: Wire = try await requestJSON(
            method: "GET",
            path: "v1/agent/runs/\(runID)",
            body: nil, idempotencyKey: nil, timeout: 4.5
        )
        guard check.cards.contains(where: { $0.cardId == card.id && $0.runId == runID && $0.status == "pending" }) else {
            throw TrainingFailure.staleRevision
        }
    }

    func cancelTurn(key: String) async {
        _ = try? await requestRaw(method: "POST", path: "v1/agent/turns/cancel",
                                  body: [:], idempotencyKey: key, timeout: 2)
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
            path: "v1/agent/cards/\(cardID.uuidString.lowercased())/decide",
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
        if let idempotencyKey {
            req.setValue(idempotencyKey, forHTTPHeaderField: "Idempotency-Key")
        }
        guard let token = await tokenProvider?(), !token.isEmpty else { throw TransportError.unavailable }
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let body {
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw TransportError.unavailable
        }
        if http.statusCode == 404 { throw TrainingFailure.staleRevision }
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
    private let requiresCloud: Bool
    private let timeoutSeconds: TimeInterval
    private let now: @Sendable () -> Date

    private var turnGeneration: UInt64 = 0
    private var activeTask: Task<Void, Never>?
    private var pendingRemoteKey: String?

    init(
        accountKey: String = LocalAchievementStore.defaultAccountID,
        journal: any PhoneJournal,
        planStore: any PhonePlanStore,
        nutritionStore: any PhoneNutritionStore,
        bodyMetricsStore: (any PhoneBodyMetricsStore)? = nil,
        trainingGoals: @escaping @MainActor @Sendable () -> TrainingGoals? = { nil },
        store: LocalAgentStore,
        transport: any AgentRemoteTransport = OfflineAgentTransport(),
        timeoutSeconds: TimeInterval = CloudAgentAdapter.defaultTimeoutSeconds,
        requiresCloud: Bool = false,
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
            trainingGoals: trainingGoals,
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
        self.requiresCloud = requiresCloud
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
        if let key = pendingRemoteKey {
            pendingRemoteKey = nil
            await transport.cancelTurn(key: key)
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
        if requiresCloud {
            do { try await transport.validatePending(card) }
            catch let failure as TrainingFailure { throw failure }
            catch { throw .unavailable }
        }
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
            } catch TrainingFailure.staleRevision {
                try? await store.removeFeedback(id: item.id)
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
        if requiresCloud { throw .unavailable }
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
        guard let context = try? await projector.project(prompt: prompt) else {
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
        guard generation == turnGeneration, !Task.isCancelled else { return }
        if requiresCloud { pendingRemoteKey = idempotencyKey }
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
            pendingRemoteKey = nil
            try? await store.saveSessionID(remote.sessionID)
            var persistedCards: [AgentDecisionCard] = []
            // 旧服务可能对分析问题一并下发草案，咨询时不落盘、不恢复。
            let analysisOnly = Self.isAnalysisOnly(prompt)
            if !analysisOnly && !remote.cards.isEmpty {
                continuation.yield(.phase(code: "validating_card"))
            }
            for card in remote.cards where !analysisOnly {
                // 端侧二次校验动作库，屏蔽越界卡片
                guard card.kind != .retiredCartEdit else { continue }
                if card.kind == .planDiff || card.kind == .deloadSuggestion {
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
                guard (try? await store.upsertCard(card)) != nil,
                      (try? await store.pendingCards().contains(where: { $0.id == card.id })) == true else { continue }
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
                toolTrace: remote.toolTrace,
                cardIDs: persistedCards.map(\.id),
                createdAt: now(),
                isRead: false
            )
            let savedMsg = (try? await store.appendMessage(replyMsg)) ?? replyMsg
            continuation.yield(.completed(mode: remote.sourceMode, message: savedMsg))
            return
        }

        if requiresCloud {
            pendingRemoteKey = nil
            let failure = AgentSessionMessage(role: .assistant, scene: scene,
                text: "未收到服务回执。请先刷新核对，避免重复发送。", status: .failed)
            continuation.yield(.degraded(reason: "cloud_unconfirmed", fallbackMessage: failure, fallbackCards: []))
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
            let reply: String
            switch status {
            case .suspectedPlateau:
                let tip: String = switch band {
                case .nearMaintenance, .surplus: "先核对最近一周的份量、饮料和烹调用油。"
                case .deficit: "先保持目前的饮食节奏，回看近期活动量和睡眠有没有变化。"
                case .unknown: "先记一周的饮食和活动量，看看与之前有哪些变化。"
                }
                reply = "最近体重或体脂变化很小，可能进入减脂平台期。\n\n\(tip) 在相近时间称重，比较前后两周的平均值，再决定是否要调整。"
            case .progressing:
                reply = "体重或体脂仍在下降，暂时没有平台期的迹象。保持现有节奏，每周看一次平均值。"
            case .rebounding:
                reply = "近期体重或体脂均值有所回升。先看看称重时间和饮食变化，再比较下一周的平均值。"
            case .insufficientData:
                reply = "目前还无法判断是否进入平台期。可以在相近时间记录晨重或体脂，持续两周再看。"
            }
            guard Self.requestsMealDraft(prompt),
                  let card = await buildOfflineMealPlanCard(localDate: context.localDate, goal: .fatLoss,
                                                            context: context, idempotencyKey: idempotencyKey,
                                                            expiry: expiry) else { return (reply, []) }
            return (reply + "\n\n今天的餐单已拟好，确认后再加入排餐。", [card])
        }

        if Self.wantsWeakMuscleAnalysis(prompt) {
            let zones = Self.weakZones(counts: context.muscleLoadSets,
                                       excluding: Set(context.avoidZones + context.highLoadZones48h),
                                       legacy: context.undertrainedZones)
            guard !zones.isEmpty else {
                return ("当前没有需要优先补强的部位。可以继续观察各部位的组数变化。", [])
            }
            let names = zones.map { zone in
                let title = FitnessReport.Region.title(for: zone)
                guard let count = context.muscleLoadSets?[zone.rawValue] else { return title }
                let percent = (min(12, count) * 100 + 6) / 12
                return "\(title) \(count) 组（\(percent)%）"
            }
            let ops = zones.map(Self.suggestedOperation(forWeakZone:))
            let actions = ops.compactMap { op -> String? in
                guard case .add(_, let item) = op else { return nil }
                return ExerciseCatalog.definition(for: item.exerciseID)?.displayName
            }
            let reply = "练得相对少的部位依次是" + names.joined(separator: "、") + "。\n\n"
                + "可以按顺序练" + actions.joined(separator: "、") + "，各做 2 组，每组 10 次，单侧动作每侧 10 次。"
            guard Self.requestsStrengthPlan(prompt), !ops.isEmpty else { return (reply, []) }
            let card = AgentDecisionCard(
                accountKey: accountKey, kind: .planDiff, sourceMode: .localTier1,
                title: "薄弱肌群补强计划",
                rationale: names.joined(separator: "、") + "，优先补上这些部位的训练。",
                actionLabel: "确认加入周计划", idempotencyKey: "tier1:\(idempotencyKey):weak",
                expectedPlanRevision: context.weeklyPlanRevision, operations: ops, createdAt: now(), expiresAt: expiry
            )
            return (reply + "\n\n确认后再加入周计划。", [card])
        }
        let requested = Self.requestsTrainingChange(prompt)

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

        guard requested else {
            return ("本机暂时无法回答这个问题，请稍后再试。", [])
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
                    expectedCalendarRevision: context.calendarScheduleRevision,
                    calendarPlans: proposed,
                    createdAt: now(),
                    expiresAt: expiry
                )
                return ("已由本机规则引擎为你排好未来 7 天训练日历。点击下方卡片确认后，会立即同步到健康日历。", [calendarCard])
            }
        }

        let highLoadZones = Set(context.highLoadZones48h.compactMap(AvatarMuscleZone.init(rawValue:)))
        guard scene == .planCoach || scene == .weeklyReview,
              let plan = try? await planStore.weeklyPlan(), plan.revision == context.weeklyPlanRevision,
              let profile = try? await planStore.profile() else {
            return ("当前离线，已保留你的安排。", [])
        }
        let suggestions = plan.days.filter { !$0.isRestDay }.flatMap { day in
            PlanAdvisorEngine.inspect(items: day.items, weekday: day.weekday, profile: profile,
                                      highLoadZones48h: highLoadZones)
        }
        // 同一份周计划只提出一项修改，确认后基于新版本重新评估。
        guard let suggestion = suggestions.first(where: { !$0.operations.isEmpty }) else {
            return ("已在本机检查周计划，目前没有需要调整的安排。", [])
        }
        let card = AgentDecisionCard(
            accountKey: accountKey, kind: .planDiff, sourceMode: .localTier1,
            title: suggestion.title, rationale: suggestion.rationale, actionLabel: suggestion.actionLabel,
            idempotencyKey: "tier1:\(idempotencyKey):weekly", expectedPlanRevision: plan.revision,
            operations: suggestion.operations, createdAt: now(), expiresAt: expiry
        )
        return ("已在本机检查周计划，确认后才会调整日程。", [card])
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
        let text = prompt.lowercased()
        return ["平台期", "掉秤慢", "体重不动", "瘦不下来", "plateau"].contains(where: text.contains)
            || (text.contains("卡住") && (text.contains("减脂") || text.contains("体重")))
    }

    private static func wantsWeakMuscleAnalysis(_ prompt: String) -> Bool {
        let text = prompt.lowercased()
        if ["练得少", "肌群均衡", "补强", "undertrained", "weak muscle"].contains(where: text.contains) { return true }
        return ["薄弱", "短板", "哪块", "弱项"].contains(where: text.contains)
            && ["训练", "肌", "部位", "练", "健身"].contains(where: text.contains)
    }

    static func isAnalysisOnly(_ prompt: String) -> Bool {
        guard wantsPlateauAnalysis(prompt) || wantsWeakMuscleAnalysis(prompt) else { return false }
        return !requestsStrengthPlan(prompt) && !requestsMealDraft(prompt)
    }

    // 将「先看看……，再帮我安排……」的委托与前面的分析分开判断。
    private static func actionClauses(_ prompt: String) -> [String] {
        let text = prompt.lowercased().filter { !$0.isWhitespace }
        return text.split { "，,。；;？！?!并".contains($0) }.map(String.init).filter { clause in
            !["不要", "不用", "别", "不需要", "不想", "先不", "如何", "怎么", "为什么", "合理吗",
              "看看", "查看", "是否", "只问", "只想", "建议吗", "请问"].contains(where: clause.contains)
        }
    }

    private static func requestsStrengthPlan(_ prompt: String) -> Bool {
        actionClauses(prompt).contains { clause in
            if requestsTrainingChange(clause) { return true }
            guard ["训练计划", "补强计划", "周计划", "训练表"].contains(where: clause.contains) else { return false }
            return ["安排", "制定", "生成", "给我一", "设计", "帮我排"].contains(where: clause.contains)
        }
    }

    private static func requestsMealDraft(_ prompt: String) -> Bool {
        actionClauses(prompt).contains { clause in
            guard wantsMealPlan(clause) || clause.contains("三餐") else { return false }
            return ["安排", "定制", "制定", "生成", "给我一", "帮我排", "写入", "设计"].contains(where: clause.contains)
                || clause.hasPrefix("排餐")
        }
    }

    static func weakZones(counts: [String: Int]?, excluding excluded: Set<String>, legacy: [String]) -> [AvatarMuscleZone] {
        let order: [AvatarMuscleZone] = [.chest, .shoulders, .back, .legs, .abs, .arms]
        guard let counts else {
            return Array(legacy.filter { !excluded.contains($0) }.compactMap(AvatarMuscleZone.init(rawValue:)).prefix(3))
        }
        guard order.allSatisfy({ (counts[$0.rawValue] ?? -1) >= 0 }) else { return [] }
        let eligible = order.filter { !excluded.contains($0.rawValue) && counts[$0.rawValue, default: 6] < 6 }
        return Array(eligible.sorted { counts[$0.rawValue, default: 6] < counts[$1.rawValue, default: 6] }.prefix(3))
    }

    private static func suggestedOperation(forWeakZone zone: AvatarMuscleZone) -> PlanOperation {
        let id: String = switch zone {
        case .legs: "bodyweight-squat"
        case .back: "single_arm_dumbbell_row"
        case .chest: "dumbbell_bench_press"
        case .shoulders: "dumbbell_lateral_raise"
        case .arms: "dumbbell_bicep_curl"
        case .abs: "crunch"
        }
        return .add(weekday: nil, item: PlanExerciseItem(exerciseID: id, targetSets: 2,
                                                         targetRepsMin: 10, targetRepsMax: 10))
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

    // 独立本机模式没有模型来判断指代，只有明确的操作请求才能生成训练草案。
    private static func requestsTrainingChange(_ prompt: String) -> Bool {
        let text = prompt.lowercased().filter { !$0.isWhitespace }
        let discussion = ["不要", "不用", "不想", "不需要", "先不", "别", "取消", "只想", "只问",
                          "为什么", "为何", "怎么", "如何", "是否", "合理吗", "合适吗", "怎么样",
                          "好不好", "可行吗", "看看", "查看", "查询", "解释", "评价", "分析下", "请问", "是什么",
                          "在哪", "哪里", "don't", "donot", "why", "howto"]
        guard !discussion.contains(where: text.contains) else { return false }
        let target = ["训练", "计划", "日历", "排表", "排课", "排期", "课表", "健身", "补强", "calendar", "workout", "training", "plan"]
        guard target.contains(where: text.contains) || !parseWeekdayMuscleSchedule(from: prompt).isEmpty else { return false }
        let commands = ["排进", "排入", "排到", "写入", "写进", "创建", "生成", "制定", "规划", "修改",
                        "调整", "优化", "更新", "添加", "加入", "编排", "定制", "加练", "排个", "排一下"]
        if commands.contains(where: text.hasPrefix) { return true }
        let requests = ["帮我", "给我", "替我", "请", "麻烦", "能不能", "可以帮", "我想让你"]
        let actions = commands + ["排", "拟", "设计", "做一", "列一", "写一", "写份"]
        return (requests.contains(where: text.contains) && actions.contains(where: text.contains))
            || ["安排", "排一", "schedule", "create", "planmy"].contains(where: text.hasPrefix)
            || ["排进日历", "写进日历", "加入日历", "写入日历"].contains(where: text.contains)
    }

    private static func wantsCalendarSchedule(_ prompt: String) -> Bool {
        let lowered = prompt.lowercased()
        let keywords = ["日历", "排期", "排课", "排表", "周计划", "一周", "这周", "本周", "下周", "训练表", "calendar", "schedule"]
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
