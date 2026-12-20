import Foundation
import TrainingCore

/// Personal Agent 输出模式（区分纯本机 Tier-1 规则兜底与云端个性化推理）。
enum AgentSourceMode: String, Codable, Sendable, Equatable {
    case localTier1 = "local_tier1"
    case cloudPersonalized = "cloud_personalized"
}

/// 墨驰个人智能体对话与评估场景。
enum AgentScene: String, Codable, Sendable, Equatable {
    case general
    case planCoach = "plan_coach"
    case postWorkout = "post_workout"
    case nutrition
    case weeklyReview = "weekly_review"
}

/// 对话消息角色（对齐 `pf-mochi-conversation.md` 单账号唯一私人对话）。
enum AgentMessageRole: String, Codable, Sendable, Equatable {
    case user
    case assistant
    case proactive
}

/// 用户输入渠道标记（供前端读屏与回放区分语音转写与文字打字）。
enum AgentMessageInputKind: String, Codable, Sendable, Equatable {
    case text
    case voiceTranscript = "voice_transcript"
    case systemBrief = "system_brief"
}

/// 单条消息投递生命周期状态。
enum AgentMessageStatus: String, Codable, Sendable, Equatable {
    case pending
    case delivered
    case failed
    case canceled
}

/// 由服务端实际执行的分析回执。旧会话、普通问答均可没有此项。
struct AgentToolTrace: Codable, Equatable, Sendable {
    let name: String
    let callId: String
    let invokedBy: String
    let plateauStatus: String
    let calorieBalanceBand: String
    let recommendation: String
    var trackedBodyDaysLast28: Int?
    var activeTrainingDaysLast14: Int?
    var trackedIntakeDaysLast7: Int?
    var localDate: String?
    var status: String?

    var isPlateauAnalysis: Bool {
        name == "analyze_fat_loss_plateau" && !callId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        (invokedBy == "model" || invokedBy == "server")
    }
}

/// 单账号私人墨驰对话中的一条持久化消息。
struct AgentSessionMessage: Identifiable, Sendable, Codable, Equatable {
    let id: UUID
    let idempotencyKey: String
    let role: AgentMessageRole
    let inputKind: AgentMessageInputKind
    let scene: AgentScene
    var text: String
    var status: AgentMessageStatus
    let sourceMode: AgentSourceMode?
    let toolTrace: AgentToolTrace?
    var cardIDs: [UUID]
    let createdAt: Date
    var isRead: Bool

    init(
        id: UUID = UUID(),
        idempotencyKey: String = UUID().uuidString,
        role: AgentMessageRole,
        inputKind: AgentMessageInputKind = .text,
        scene: AgentScene = .general,
        text: String,
        status: AgentMessageStatus = .delivered,
        sourceMode: AgentSourceMode? = nil,
        toolTrace: AgentToolTrace? = nil,
        cardIDs: [UUID] = [],
        createdAt: Date = .now,
        isRead: Bool = true
    ) {
        self.id = id
        self.idempotencyKey = idempotencyKey
        self.role = role
        self.inputKind = inputKind
        self.scene = scene
        self.text = text
        self.status = status
        self.sourceMode = sourceMode
        self.toolTrace = toolTrace
        self.cardIDs = cardIDs
        self.createdAt = createdAt
        self.isRead = isRead
    }
}

/// 类型化决策卡类别（借鉴 Linger `TypedCard`，云端零直写权，所有变更经端侧确认生效）。
enum DecisionCardKind: String, Codable, Sendable, Equatable {
    case planDiff = "plan_diff"
    case retiredCartEdit = "cart_edit" // 仅读取旧版卡片，不能执行。
    case calendarPlan = "calendar_plan"
    case mealPlan = "meal_plan"
    case mealSwap = "meal_swap"
    case deloadSuggestion = "deload_suggestion"
    case proactiveCheck = "proactive_check"
}

/// 决策卡状态机（对齐 Linger `typedcard` 终态约定）。
enum DecisionCardStatus: String, Codable, Sendable, Equatable {
    case pending
    case applied
    case rejected
    case conflictDropped = "conflict_dropped"
    case expired
    case superseded
}

/// 餐食替换草案载荷（必须通过本机 `DietaryPreferences` 过敏原二次硬过滤）。
struct AgentMealSwapDraft: Sendable, Codable, Equatable {
    let localDate: String
    let slot: TrainingCore.MealSlot
    let recipeID: String
    let servings: Double

    init(localDate: String, slot: TrainingCore.MealSlot, recipeID: String, servings: Double = 1.0) {
        self.localDate = localDate
        self.slot = slot
        self.recipeID = recipeID
        self.servings = servings
    }
}

/// 类型化决策卡（结构化草案 + 乐观锁版本号 + 幂等键 + 过期边界）。
struct AgentDecisionCard: Identifiable, Sendable, Codable, Equatable {
    let id: UUID
    let accountKey: String
    let runID: String?
    let kind: DecisionCardKind
    let sourceMode: AgentSourceMode
    let title: String
    let rationale: String
    let actionLabel: String
    let idempotencyKey: String
    let expectedPlanRevision: Int?
    let expectedCalendarRevision: Int?
    let operations: [PlanOperation]
    let calendarPlans: [CalendarDayPlan]
    let mealPlans: [AgentMealSwapDraft]
    let mealSwap: AgentMealSwapDraft?
    let createdAt: Date
    let expiresAt: Date?
    var status: DecisionCardStatus

    init(
        id: UUID = UUID(),
        accountKey: String = LocalAchievementStore.defaultAccountID,
        runID: String? = nil,
        kind: DecisionCardKind,
        sourceMode: AgentSourceMode,
        title: String,
        rationale: String,
        actionLabel: String = "查看并确认",
        idempotencyKey: String = UUID().uuidString,
        expectedPlanRevision: Int? = nil,
        expectedCalendarRevision: Int? = nil,
        operations: [PlanOperation] = [],
        calendarPlans: [CalendarDayPlan] = [],
        mealPlans: [AgentMealSwapDraft] = [],
        mealSwap: AgentMealSwapDraft? = nil,
        createdAt: Date = .now,
        expiresAt: Date? = nil,
        status: DecisionCardStatus = .pending
    ) {
        self.id = id
        self.accountKey = accountKey
        self.runID = runID
        self.kind = kind
        self.sourceMode = sourceMode
        self.title = title
        self.rationale = rationale
        self.actionLabel = actionLabel
        self.idempotencyKey = idempotencyKey
        self.expectedPlanRevision = expectedPlanRevision
        self.expectedCalendarRevision = expectedCalendarRevision
        self.operations = operations
        self.calendarPlans = calendarPlans
        self.mealPlans = mealPlans
        self.mealSwap = mealSwap
        self.createdAt = createdAt
        self.expiresAt = expiresAt
        self.status = status
    }

    private enum CodingKeys: String, CodingKey {
        case id, accountKey, runID, kind, sourceMode, title, rationale, actionLabel
        case idempotencyKey, expectedPlanRevision, expectedCalendarRevision
        case operations, calendarPlans, mealPlans, mealSwap, createdAt, expiresAt, status
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        accountKey = try c.decode(String.self, forKey: .accountKey)
        runID = try c.decodeIfPresent(String.self, forKey: .runID)
        kind = try c.decode(DecisionCardKind.self, forKey: .kind)
        sourceMode = try c.decode(AgentSourceMode.self, forKey: .sourceMode)
        title = try c.decode(String.self, forKey: .title)
        rationale = try c.decode(String.self, forKey: .rationale)
        actionLabel = try c.decode(String.self, forKey: .actionLabel)
        idempotencyKey = try c.decode(String.self, forKey: .idempotencyKey)
        expectedPlanRevision = try c.decodeIfPresent(Int.self, forKey: .expectedPlanRevision)
        expectedCalendarRevision = try c.decodeIfPresent(Int.self, forKey: .expectedCalendarRevision)
        operations = try c.decodeIfPresent([PlanOperation].self, forKey: .operations) ?? []
        calendarPlans = try c.decodeIfPresent([CalendarDayPlan].self, forKey: .calendarPlans) ?? []
        mealPlans = try c.decodeIfPresent([AgentMealSwapDraft].self, forKey: .mealPlans) ?? []
        mealSwap = try c.decodeIfPresent(AgentMealSwapDraft.self, forKey: .mealSwap)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        expiresAt = try c.decodeIfPresent(Date.self, forKey: .expiresAt)
        status = try c.decode(DecisionCardStatus.self, forKey: .status)
    }
}

/// 用户对决策卡或主动留言的反馈信号（供云端 Dreaming 规则自进化使用）。
enum CardFeedbackSignal: String, Codable, Sendable, Equatable {
    case none
    case remindSooner = "remind_sooner"
    case notNeeded = "not_needed"
    case muteThisKind = "mute_this_kind"
    case wrongTime = "wrong_time"

    /// 显式反馈直接 1 次成规；隐式反馈需 2 次同类累计由 clue 晋升 active。
    var isExplicitRuleDirective: Bool {
        self == .muteThisKind || self == .wrongTime
    }
}

/// 对话单轮 SSE / 端云流式事件。
enum AgentTurnEvent: Sendable, Equatable {
    case phase(code: String)
    case textDelta(String)
    case cardProposed(AgentDecisionCard)
    case completed(mode: AgentSourceMode, message: AgentSessionMessage)
    case degraded(reason: String, fallbackMessage: AgentSessionMessage, fallbackCards: [AgentDecisionCard])
}

/// 每日主动留言本地日程设置（对齐 `pf-mochi-conversation.md` 第 4 节）。
struct DailyBriefSchedule: Sendable, Codable, Equatable {
    var enabled: Bool
    var hour: Int
    var minute: Int
    var notifySystem: Bool
    var lastDeliveredLocalDate: String?

    init(
        enabled: Bool = false,
        hour: Int = 8,
        minute: Int = 0,
        notifySystem: Bool = false,
        lastDeliveredLocalDate: String? = nil
    ) {
        self.enabled = enabled
        self.hour = min(23, max(0, hour))
        self.minute = min(59, max(0, minute))
        self.notifySystem = notifySystem
        self.lastDeliveredLocalDate = lastDeliveredLocalDate
    }
}

/// 客户端触发主动关怀评估的里程碑事件。
enum ProactiveTriggerKind: String, Codable, Sendable, Equatable {
    case dailyBrief = "daily_brief"
    case postWorkoutSaved = "post_workout_saved"
    case weeklyReview = "weekly_review"
    case homeForeground = "home_foreground"
}

struct ProactiveTrigger: Sendable, Codable, Equatable {
    let kind: ProactiveTriggerKind
    let localDate: String
    let localHour: Int
    let userReportedDiscomfort: Bool
    let hasCompletedWorkoutToday: Bool
    let isPlannedRestDay: Bool
    let plannedTitleToday: String?

    init(
        kind: ProactiveTriggerKind,
        localDate: String,
        localHour: Int,
        userReportedDiscomfort: Bool = false,
        hasCompletedWorkoutToday: Bool = false,
        isPlannedRestDay: Bool = false,
        plannedTitleToday: String? = nil
    ) {
        self.kind = kind
        self.localDate = localDate
        self.localHour = min(23, max(0, localHour))
        self.userReportedDiscomfort = userReportedDiscomfort
        self.hasCompletedWorkoutToday = hasCompletedWorkoutToday
        self.isPlannedRestDay = isPlannedRestDay
        self.plannedTitleToday = plannedTitleToday
    }
}

/// 主动评估三元结果（对齐 Linger `proactive`：`notify` / `track` / `silent`）。
enum ProactiveDecisionKind: String, Codable, Sendable, Equatable {
    case notify
    case track
    case silent
}

struct ProactiveEvaluationOutcome: Sendable, Codable, Equatable {
    let decision: ProactiveDecisionKind
    let reason: String
    let message: AgentSessionMessage?
    let card: AgentDecisionCard?
    let trackedContent: String?
}

/// Dreaming 习得规则快照（单用户 active 上限 20 条）。
struct LearnedRuleSnapshot: Identifiable, Sendable, Codable, Equatable {
    let id: String
    let state: String // "clue" | "active"
    let kindKey: String
    let ruleText: String
    let seenCount: Int
    let timeWindow: String?
    let updatedAt: String
}

/// 脱敏摘要条目快照（供透明化记忆查看与单条删除）。
struct MemorySummarySnapshot: Identifiable, Sendable, Codable, Equatable {
    let id: String
    let periodKind: String
    let localDate: String
    let summaryText: String
    let sourceRefs: [String]
}

/// 跨天跟踪事项快照（对齐 Linger `Tracking Items`）。
struct TrackingItemSnapshot: Identifiable, Sendable, Codable, Equatable {
    let id: String
    let kind: String
    let content: String
    let dueAt: String?
    let status: String
}

/// 透明化记忆总览（支持用户查看、删单条、一键清空）。
struct AgentMemorySnapshot: Sendable, Codable, Equatable {
    let profileRevision: Int
    let profileSummary: [String: String]
    let summaries: [MemorySummarySnapshot]
    let trackingItems: [TrackingItemSnapshot]
    let learnedRules: [LearnedRuleSnapshot]

    static let empty = AgentMemorySnapshot(
        profileRevision: 0,
        profileSummary: [:],
        summaries: [],
        trackingItems: [],
        learnedRules: []
    )
}

/// 待回传云端的离线卡片反馈条目（持久化于 `feedback_outbox.json`）。
struct PendingCardFeedback: Identifiable, Sendable, Codable, Equatable {
    let id: UUID
    let cardID: UUID
    let decision: DecisionCardStatus
    let feedback: CardFeedbackSignal
    let idempotencyKey: String
    let recordedAt: Date

    init(
        id: UUID = UUID(),
        cardID: UUID,
        decision: DecisionCardStatus,
        feedback: CardFeedbackSignal,
        idempotencyKey: String = UUID().uuidString,
        recordedAt: Date = .now
    ) {
        self.id = id
        self.cardID = cardID
        self.decision = decision
        self.feedback = feedback
        self.idempotencyKey = idempotencyKey
        self.recordedAt = recordedAt
    }
}

/// 今日训练查询的最小投影。私人标题、备注和训练明细不出端。
struct AgentTodayCalendar: Sendable, Codable, Equatable {
    let localDate: String
    let status: String
    let exerciseIDs: [String]
}

/// 白名单脱敏上下文快照：唯一允许发往云端 Personal Agent 的端侧业务投影。
/// 严格不包含心率、精确体重、体脂、HealthKit UUID、照片原图、原始腕部波形与私人备注。
struct DesensitizedAgentContext: Sendable, Codable, Equatable {
    let goal: FitnessGoal
    let daysPerWeek: Int
    let experience: TrainingExperience
    let equipmentEnvironment: EquipmentEnvironment
    let avoidZones: [String]
    let recent7dMuscleSets: [String: Int]
    /// 与健康页共用的六区训练度组数。来源为 reference 时与个人训练历史分开。
    let muscleLoadSets: [String: Int]?
    let muscleLoadLevels: [String: String]?
    let muscleLoadSource: String?
    let recent30dMuscleSets: [String: Int]
    let undertrainedZones: [String]
    let plateauStatus: String
    let calorieBalanceBand: String
    let trackedBodyDaysLast28: Int?
    let activeTrainingDaysLast14: Int?
    let trackedIntakeDaysLast7: Int?
    let highLoadZones48h: [String]
    let activeTrainingDaysLast7: Int
    let weeklyPlanRevision: Int
    let calendarScheduleRevision: Int
    let todayCalendar: AgentTodayCalendar?
    let allowedExerciseIDs: [String]
    let safeCandidateRecipeIDs: [String]
    let excludedAllergens: [String]
    let localDate: String
    let localHour: Int
    let localWeekday: Int

    init(
        goal: FitnessGoal,
        daysPerWeek: Int,
        experience: TrainingExperience,
        equipmentEnvironment: EquipmentEnvironment,
        avoidZones: [String],
        recent7dMuscleSets: [String: Int],
        muscleLoadSets: [String: Int]? = nil,
        muscleLoadLevels: [String: String]? = nil,
        muscleLoadSource: String? = nil,
        recent30dMuscleSets: [String: Int] = [:],
        undertrainedZones: [String] = [],
        plateauStatus: String = FatLossPlateauStatus.insufficientData.rawValue,
        calorieBalanceBand: String = CalorieBalanceBand.unknown.rawValue,
        trackedBodyDaysLast28: Int? = nil,
        activeTrainingDaysLast14: Int? = nil,
        trackedIntakeDaysLast7: Int? = nil,
        highLoadZones48h: [String],
        activeTrainingDaysLast7: Int,
        weeklyPlanRevision: Int,
        calendarScheduleRevision: Int = 0,
        todayCalendar: AgentTodayCalendar? = nil,
        allowedExerciseIDs: [String],
        safeCandidateRecipeIDs: [String],
        excludedAllergens: [String],
        localDate: String,
        localHour: Int,
        localWeekday: Int = 1
    ) {
        self.goal = goal
        self.daysPerWeek = daysPerWeek
        self.experience = experience
        self.equipmentEnvironment = equipmentEnvironment
        self.avoidZones = avoidZones
        self.recent7dMuscleSets = recent7dMuscleSets
        self.muscleLoadSets = muscleLoadSets
        self.muscleLoadLevels = muscleLoadLevels
        self.muscleLoadSource = muscleLoadSource
        self.recent30dMuscleSets = recent30dMuscleSets
        self.undertrainedZones = undertrainedZones
        self.plateauStatus = plateauStatus
        self.calorieBalanceBand = calorieBalanceBand
        self.trackedBodyDaysLast28 = trackedBodyDaysLast28
        self.activeTrainingDaysLast14 = activeTrainingDaysLast14
        self.trackedIntakeDaysLast7 = trackedIntakeDaysLast7
        self.highLoadZones48h = highLoadZones48h
        self.activeTrainingDaysLast7 = activeTrainingDaysLast7
        self.weeklyPlanRevision = weeklyPlanRevision
        self.calendarScheduleRevision = calendarScheduleRevision
        self.todayCalendar = todayCalendar
        self.allowedExerciseIDs = allowedExerciseIDs
        self.safeCandidateRecipeIDs = safeCandidateRecipeIDs
        self.excludedAllergens = excludedAllergens
        self.localDate = localDate
        self.localHour = localHour
        self.localWeekday = localWeekday
    }
}

/// 决策卡在端侧执行后的提交结果。
enum DecisionCardApplyOutcome: Sendable, Equatable {
    case appliedWeeklyPlan(WeeklyPlan)
    case appliedCalendarSchedule(WorkoutScheduleBook)
    case appliedMealPlan([PlannedMealSlot])
    case appliedMealSwap(PlannedMealSlot)
    case acknowledgedOnly
}

/// iPhone 端 Personal Agent 统一协议契约（PB → PF）。
protocol PhonePersonalAgent: Sendable {
    func conversationHistory() async throws(TrainingFailure) -> [AgentSessionMessage]
    func unreadCount() async throws(TrainingFailure) -> Int
    func markMessagesRead(upTo messageID: UUID) async throws(TrainingFailure)
    func draftText() async throws(TrainingFailure) -> String
    func saveDraftText(_ text: String) async throws(TrainingFailure)
    func clearConversation() async throws(TrainingFailure)

    func dailyBriefSchedule() async throws(TrainingFailure) -> DailyBriefSchedule
    func saveDailyBriefSchedule(_ schedule: DailyBriefSchedule) async throws(TrainingFailure)

    func sendTurn(
        scene: AgentScene,
        prompt: String,
        inputKind: AgentMessageInputKind,
        idempotencyKey: String
    ) async -> AsyncStream<AgentTurnEvent>
    func cancelActiveTurn() async

    func evaluateProactive(trigger: ProactiveTrigger) async throws(TrainingFailure) -> ProactiveEvaluationOutcome

    func pendingCards() async throws(TrainingFailure) -> [AgentDecisionCard]
    func applyCard(_ card: AgentDecisionCard, feedback: CardFeedbackSignal) async throws(TrainingFailure) -> DecisionCardApplyOutcome
    func dismissCard(_ card: AgentDecisionCard, feedback: CardFeedbackSignal) async throws(TrainingFailure)
    @discardableResult
    func flushPendingFeedback() async -> Int

    func memorySnapshot() async throws(TrainingFailure) -> AgentMemorySnapshot
    func deleteMemoryEntry(targetType: String, targetID: String) async throws(TrainingFailure)
    func clearCloudMemory() async throws(TrainingFailure)
}
