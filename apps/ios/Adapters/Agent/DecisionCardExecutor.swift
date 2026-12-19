import Foundation
import TrainingCore

/// 类型化决策卡端侧硬校验与事务执行器（借鉴 Linger `typedcard/decision.go`）。
///
/// 执行顺序（任一步失败则原子中止，绝不触碰 `LocalJournal` 已完成组）：
/// 1. 校验卡片归属当前账号、处于 `.pending` 且未过期；
/// 2. 对计划/购物车卡片执行 `WorkoutPlanEngine.validate`（887 动作库防幻觉 + 安全组次参数门禁）；
/// 3. 对餐食替换卡片执行本机 `DietaryPreferences` 过敏原与素食二次硬过滤；
/// 4. 校验 `expectedPlanRevision` / `expectedCartRevision` 乐观锁后原子写入 `LocalPlanStore` 或 `LocalNutritionStore`；
/// 5. 更新本地卡片终态并将反馈入队 `feedback_outbox.json` 待回报云端 Dreaming。
actor DecisionCardExecutor {
    private let accountKey: String
    private let planStore: any PhonePlanStore
    private let nutritionStore: any PhoneNutritionStore
    private let agentStore: LocalAgentStore
    private let now: @Sendable () -> Date

    init(
        accountKey: String = LocalAchievementStore.defaultAccountID,
        planStore: any PhonePlanStore,
        nutritionStore: any PhoneNutritionStore,
        agentStore: LocalAgentStore,
        now: @escaping @Sendable () -> Date = { .now }
    ) {
        self.accountKey = accountKey
        self.planStore = planStore
        self.nutritionStore = nutritionStore
        self.agentStore = agentStore
        self.now = now
    }

    func apply(
        _ card: AgentDecisionCard,
        feedback: CardFeedbackSignal = .none
    ) async throws(TrainingFailure) -> DecisionCardApplyOutcome {
        guard card.accountKey == accountKey else {
            throw .denied
        }
        guard card.status == .pending else {
            throw .staleRevision
        }
        if let expiresAt = card.expiresAt, expiresAt <= now() {
            try await agentStore.updateCardStatus(id: card.id, status: .expired)
            throw .staleRevision
        }

        let outcome: DecisionCardApplyOutcome
        switch card.kind {
        case .planDiff, .deloadSuggestion:
            guard !card.operations.isEmpty else {
                throw .invalidInput
            }
            try WorkoutPlanEngine.validate(card.operations)
            let expectedRevision = card.expectedPlanRevision ?? (try await planStore.weeklyPlan().revision)
            do {
                let updated = try await planStore.applyPlanOperations(card.operations, expectedRevision: expectedRevision)
                outcome = .appliedWeeklyPlan(updated)
            } catch let failure {
                if failure == .staleRevision {
                    try await agentStore.updateCardStatus(id: card.id, status: .conflictDropped)
                    try await agentStore.enqueueFeedback(
                        PendingCardFeedback(
                            cardID: card.id,
                            decision: .conflictDropped,
                            feedback: feedback,
                            idempotencyKey: "decide:\(card.id.uuidString):conflict",
                            recordedAt: now()
                        )
                    )
                }
                throw failure
            }

        case .cartEdit:
            guard !card.operations.isEmpty else {
                throw .invalidInput
            }
            try WorkoutPlanEngine.validate(card.operations)
            let expectedRevision = card.expectedCartRevision ?? (try await planStore.cart().revision)
            do {
                let updated = try await planStore.applyCartOperations(card.operations, expectedRevision: expectedRevision)
                outcome = .appliedWorkoutCart(updated)
            } catch let failure {
                if failure == .staleRevision {
                    try await agentStore.updateCardStatus(id: card.id, status: .conflictDropped)
                    try await agentStore.enqueueFeedback(
                        PendingCardFeedback(
                            cardID: card.id,
                            decision: .conflictDropped,
                            feedback: feedback,
                            idempotencyKey: "decide:\(card.id.uuidString):conflict",
                            recordedAt: now()
                        )
                    )
                }
                throw failure
            }

        case .calendarPlan:
            guard !card.calendarPlans.isEmpty, card.calendarPlans.count <= 14 else {
                throw .invalidInput
            }
            var normalizedPlans: [CalendarDayPlan] = []
            normalizedPlans.reserveCapacity(card.calendarPlans.count)
            for day in card.calendarPlans {
                guard let normalized = day.normalized() else {
                    throw .invalidInput
                }
                if !normalized.isRestDay && !normalized.items.isEmpty {
                    try WorkoutPlanEngine.validate(
                        normalized.items.map { .add(weekday: nil, item: $0) }
                    )
                }
                normalizedPlans.append(normalized)
            }
            if let expectedRevision = card.expectedCalendarRevision {
                let currentBook = try await planStore.calendarSchedule()
                guard currentBook.revision == expectedRevision else {
                    try await agentStore.updateCardStatus(id: card.id, status: .conflictDropped)
                    try await agentStore.enqueueFeedback(
                        PendingCardFeedback(
                            cardID: card.id,
                            decision: .conflictDropped,
                            feedback: feedback,
                            idempotencyKey: "decide:\(card.id.uuidString):conflict",
                            recordedAt: now()
                        )
                    )
                    throw .staleRevision
                }
            }
            let updatedBook = try await planStore.saveCalendarPlans(normalizedPlans)
            outcome = .appliedCalendarSchedule(updatedBook)

        case .mealPlan:
            let drafts = card.mealPlans.isEmpty ? (card.mealSwap.map { [$0] } ?? []) : card.mealPlans
            guard !drafts.isEmpty, drafts.count <= 21 else {
                throw .invalidInput
            }
            // 先全量校验日期、份量与本机过敏原/纯素安全候选集，避免半写入
            for draft in drafts {
                guard CalendarDayPlan.isValidLocalDateKey(draft.localDate),
                      draft.servings.isFinite, draft.servings >= 0.5, draft.servings <= 5.0 else {
                    throw .invalidInput
                }
                let safeRecipes = try await nutritionStore.recommendRecipes(for: draft.slot, goal: nil)
                guard safeRecipes.contains(where: { $0.id == draft.recipeID }) else {
                    throw .invalidInput
                }
            }
            var scheduledAll: [PlannedMealSlot] = []
            scheduledAll.reserveCapacity(drafts.count)
            for draft in drafts {
                let scheduled = try await nutritionStore.schedulePlannedMeal(
                    localDate: draft.localDate,
                    slot: draft.slot,
                    recipeID: draft.recipeID,
                    servings: draft.servings
                )
                scheduledAll.append(scheduled)
            }
            outcome = .appliedMealPlan(scheduledAll)

        case .mealSwap:
            guard let draft = card.mealSwap ?? card.mealPlans.first,
                  CalendarDayPlan.isValidLocalDateKey(draft.localDate),
                  draft.servings.isFinite, draft.servings >= 0.5, draft.servings <= 5.0 else {
                throw .invalidInput
            }
            let safeRecipes = try await nutritionStore.recommendRecipes(for: draft.slot, goal: nil)
            guard safeRecipes.contains(where: { $0.id == draft.recipeID }) else {
                // 端侧过敏原/素食二次硬过滤：不在本机安全候选集中的菜谱一律拦截
                throw .invalidInput
            }
            let scheduled = try await nutritionStore.schedulePlannedMeal(
                localDate: draft.localDate,
                slot: draft.slot,
                recipeID: draft.recipeID,
                servings: draft.servings
            )
            outcome = .appliedMealSwap(scheduled)

        case .proactiveCheck:
            outcome = .acknowledgedOnly
        }

        try await agentStore.upsertCard(
            AgentDecisionCard(
                id: card.id,
                accountKey: card.accountKey,
                runID: card.runID,
                kind: card.kind,
                sourceMode: card.sourceMode,
                title: card.title,
                rationale: card.rationale,
                actionLabel: card.actionLabel,
                idempotencyKey: card.idempotencyKey,
                expectedPlanRevision: card.expectedPlanRevision,
                expectedCartRevision: card.expectedCartRevision,
                expectedCalendarRevision: card.expectedCalendarRevision,
                operations: card.operations,
                calendarPlans: card.calendarPlans,
                mealPlans: card.mealPlans,
                mealSwap: card.mealSwap,
                createdAt: card.createdAt,
                expiresAt: card.expiresAt,
                status: .applied
            )
        )
        try await agentStore.enqueueFeedback(
            PendingCardFeedback(
                cardID: card.id,
                decision: .applied,
                feedback: feedback,
                idempotencyKey: "decide:\(card.id.uuidString):applied",
                recordedAt: now()
            )
        )
        return outcome
    }

    func dismiss(
        _ card: AgentDecisionCard,
        feedback: CardFeedbackSignal = .notNeeded
    ) async throws(TrainingFailure) {
        guard card.accountKey == accountKey else {
            throw .denied
        }
        try await agentStore.updateCardStatus(id: card.id, status: .rejected)
        try await agentStore.enqueueFeedback(
            PendingCardFeedback(
                cardID: card.id,
                decision: .rejected,
                feedback: feedback,
                idempotencyKey: "decide:\(card.id.uuidString):rejected",
                recordedAt: now()
            )
        )
    }
}
