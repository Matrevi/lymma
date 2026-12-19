import Foundation
import TrainingCore

/// iOS 端 AI 推理调用错误类型（精确区分未授权、非主动帧、迟到丢弃与配额上限）。
enum InferenceFailure: Error, Sendable, Equatable {
    case consentRequired
    case userActionRequired
    case invalidImage
    case staleResponse
    case quotaExceeded
    case unavailable
}

/// 一次告知用户同意持久化记录（按账号隔离保存，同意一次后不再重复阻断弹窗）。
struct InferenceConsentRecord: Sendable, Codable, Equatable {
    static let currentPolicyVersion = "v1"

    let hasConsented: Bool
    let consentedAt: Date?
    let policyVersion: String

    init(
        hasConsented: Bool = false,
        consentedAt: Date? = nil,
        policyVersion: String = InferenceConsentRecord.currentPolicyVersion
    ) {
        self.hasConsented = hasConsented
        self.consentedAt = consentedAt
        self.policyVersion = policyVersion
    }
}

/// 推理响应来源标识。
enum InferenceSourceKind: String, Codable, Sendable, Equatable {
    case provider
    case providerFallbackFormat = "provider_fallback_format"
    case deterministicFallback = "deterministic_fallback"
}

/// 1. 器械识别结果（动作教学口诀由本地动作库硬编码展示，绝不由 VLM 编造）。
struct EquipmentRecognitionResult: Sendable, Codable, Equatable {
    let equipmentName: String
    let equipmentEnum: String
    let candidateExerciseIDs: [String]
    let confidence: Double
    let source: InferenceSourceKind
}

/// 2. 哑铃/配重片重量刻度识别结果。
struct WeightRecognitionResult: Sendable, Codable, Equatable {
    let value: Double?
    let unit: String
    let loadScope: String
    let confidence: Double
    let source: InferenceSourceKind
}

/// 3. 拍餐/文字记餐分项草稿（需用户用 0.5x–2.0x 滑块确认后方可入账）。
struct MealDraftItem: Identifiable, Sendable, Codable, Equatable {
    let id: String
    let name: String
    let grams: Double
    let calories: Double
    let proteinGrams: Double
    let carbsGrams: Double
    let fatGrams: Double
    let confidence: Double

    init(
        id: String = UUID().uuidString,
        name: String,
        grams: Double,
        calories: Double,
        proteinGrams: Double,
        carbsGrams: Double,
        fatGrams: Double,
        confidence: Double
    ) {
        self.id = id
        self.name = name
        self.grams = grams
        self.calories = calories
        self.proteinGrams = proteinGrams
        self.carbsGrams = carbsGrams
        self.fatGrams = fatGrams
        self.confidence = confidence
    }
}

struct MealRecognitionResult: Sendable, Codable, Equatable {
    let items: [MealDraftItem]
    let totalCalories: Double
    let totalProteinGrams: Double
    let totalCarbsGrams: Double
    let totalFatGrams: Double
    let macroConsistencyOK: Bool
    let disclaimer: String
    let source: InferenceSourceKind
}

/// 4. 练后 AI 改进建议与分时食谱（经手机端过敏原硬过滤二次校验）。
struct PostWorkoutAdviceResult: Sendable, Codable, Equatable {
    let coachingSummary: String
    let focusTips: [String]
    let recommendedRecipeID: String?
    let recipeReason: String
    let allergenSafe: Bool
    let disclaimer: String
    let source: InferenceSourceKind
}

/// 5. AI 计划编排顾问单条待确认改动。
struct PlanCoachMutation: Identifiable, Sendable, Codable, Equatable {
    enum Operation: String, Codable, Sendable, Equatable {
        case add
        case remove
        case reorder
        case updateTarget = "update_target"
        case setRestDay = "set_rest_day"
    }

    let id: String
    let op: Operation
    let exerciseID: String?
    let targetSets: Int?
    let targetReps: Int?
    let weekday: Int?
    let reason: String

    init(
        id: String = UUID().uuidString,
        op: Operation,
        exerciseID: String?,
        targetSets: Int? = nil,
        targetReps: Int? = nil,
        weekday: Int? = nil,
        reason: String
    ) {
        self.id = id
        self.op = op
        self.exerciseID = exerciseID
        self.targetSets = targetSets
        self.targetReps = targetReps
        self.weekday = weekday
        self.reason = reason
    }
}

/// AI 计划编排待确认 Diff 草案（绝不自动落盘）。
struct PlanCoachDraftResult: Sendable, Codable, Equatable {
    let explanation: String
    let mutations: [PlanCoachMutation]
    let rejectedHallucinations: [String]
    let requiresUserConfirmation: Bool
    let source: InferenceSourceKind
}

/// 6. 可选静态准备构图核对结果（仅辅助提示，绝不影响计次）。
struct PrepFramingCheckResult: Sendable, Codable, Equatable {
    let framingStatus: String
    let tips: [String]
    let confidence: Double
    let affectsRepCount: Bool
    let source: InferenceSourceKind
}

/// iPhone 端安全 AI 推理客户端契约（PB → PF）。
protocol PhoneInferenceClient: Sendable {
    func consentRecord() async -> InferenceConsentRecord
    func recordConsent() async throws(TrainingFailure)
    func revokeConsent() async throws(TrainingFailure)
    func cancelInFlightVision() async
    func cancelInFlightText() async

    func recognizeEquipment(imageData: Data) async throws(InferenceFailure) -> EquipmentRecognitionResult
    func recognizeWeight(imageData: Data) async throws(InferenceFailure) -> WeightRecognitionResult
    func estimateMeal(imageData: Data?, mealText: String?) async throws(InferenceFailure) -> MealRecognitionResult
    func postWorkoutAdvice(
        completionRate: Double,
        cueTags: [String],
        goal: FitnessGoal,
        mealSlot: MealSlot,
        preferences: DietaryPreferences
    ) async throws(InferenceFailure) -> PostWorkoutAdviceResult
    func planCoach(
        goal: FitnessGoal,
        weeklyFrequency: Int,
        equipmentProfile: String,
        cartExerciseIDs: [String],
        userPrompt: String
    ) async throws(InferenceFailure) -> PlanCoachDraftResult
    func prepCheck(imageData: Data, userInitiated: Bool) async throws(InferenceFailure) -> PrepFramingCheckResult
}
