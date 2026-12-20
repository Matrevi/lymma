import Foundation
import TrainingCore

/// 推理服务远端传输抽象（支持 URLSession 真实网关与离线/测试替身）。
protocol InferenceRemoteTransport: Sendable {
    func recognizeEquipment(imageBase64: String, allowedExerciseIDs: [String]) async throws -> EquipmentRecognitionResult
    func recognizeWeight(imageBase64: String) async throws -> WeightRecognitionResult
    func estimateMeal(imageBase64: String?, mealText: String?) async throws -> MealRecognitionResult
    func postWorkoutAdvice(
        completionRate: Double,
        cueTags: [String],
        goal: String,
        mealSlot: String,
        allergens: [String],
        candidateRecipes: [(id: String, title: String, allergens: [String])]
    ) async throws -> PostWorkoutAdviceResult
    func planCoach(
        goal: String,
        weeklyFrequency: Int,
        equipmentProfile: String,
        userPrompt: String,
        allowedExerciseIDs: [String]
    ) async throws -> PlanCoachDraftResult
    func prepCheck(imageBase64: String, userInitiated: Bool) async throws -> PrepFramingCheckResult
}

/// 默认离线传输：抛出离线错误，触发 `InferenceClient` 无缝切回本机确定性兜底引擎。
struct OfflineInferenceTransport: InferenceRemoteTransport {
    struct OfflineError: Error {}

    func recognizeEquipment(imageBase64: String, allowedExerciseIDs: [String]) async throws -> EquipmentRecognitionResult {
        throw OfflineError()
    }
    func recognizeWeight(imageBase64: String) async throws -> WeightRecognitionResult {
        throw OfflineError()
    }
    func estimateMeal(imageBase64: String?, mealText: String?) async throws -> MealRecognitionResult {
        throw OfflineError()
    }
    func postWorkoutAdvice(
        completionRate: Double,
        cueTags: [String],
        goal: String,
        mealSlot: String,
        allergens: [String],
        candidateRecipes: [(id: String, title: String, allergens: [String])]
    ) async throws -> PostWorkoutAdviceResult {
        throw OfflineError()
    }
    func planCoach(
        goal: String,
        weeklyFrequency: Int,
        equipmentProfile: String,
        userPrompt: String,
        allowedExerciseIDs: [String]
    ) async throws -> PlanCoachDraftResult {
        throw OfflineError()
    }
    func prepCheck(imageBase64: String, userInitiated: Bool) async throws -> PrepFramingCheckResult {
        throw OfflineError()
    }
}

/// 对接 `services/inference` `/v1/inference/*` 的 URLSession 客户端（视觉 10 s / 文本 4.5 s 超时）。
struct URLSessionInferenceTransport: InferenceRemoteTransport {
    static let visionTimeout: TimeInterval = 10.0
    static let textTimeout: TimeInterval = 4.5

    enum TransportError: Error {
        case quotaExceeded
        case unavailable
    }

    let baseURL: URL
    let tokenProvider: BearerTokenProvider?
    let allowImages: Bool
    let session: URLSession

    init(baseURL: URL, tokenProvider: BearerTokenProvider? = nil, session: URLSession = .shared, allowImages: Bool = false) {
        self.baseURL = baseURL
        self.tokenProvider = tokenProvider
        self.allowImages = allowImages
        self.session = session
    }

    func recognizeEquipment(imageBase64: String, allowedExerciseIDs: [String]) async throws -> EquipmentRecognitionResult {
        struct Wire: Decodable {
            let equipment_name: String
            let equipment_enum: String
            let candidate_exercise_ids: [String]
            let confidence: Double
            let source: String
        }
        let wire: Wire = try await post(
            path: "v1/inference/equipment",
            body: ["imageBase64": imageBase64, "allowedExerciseIds": allowedExerciseIDs],
            timeout: Self.visionTimeout
        )
        return EquipmentRecognitionResult(
            equipmentName: wire.equipment_name,
            equipmentEnum: wire.equipment_enum,
            candidateExerciseIDs: wire.candidate_exercise_ids,
            confidence: wire.confidence,
            source: try Self.decodeSource(wire.source)
        )
    }

    func recognizeWeight(imageBase64: String) async throws -> WeightRecognitionResult {
        struct Wire: Decodable {
            let value: Double?
            let unit: String
            let load_scope: String
            let confidence: Double
            let source: String
        }
        let wire: Wire = try await post(
            path: "v1/inference/weight",
            body: ["imageBase64": imageBase64],
            timeout: Self.visionTimeout
        )
        return WeightRecognitionResult(
            value: wire.value,
            unit: wire.unit,
            loadScope: wire.load_scope,
            confidence: wire.confidence,
            source: try Self.decodeSource(wire.source)
        )
    }

    func estimateMeal(imageBase64: String?, mealText: String?) async throws -> MealRecognitionResult {
        struct WireItem: Decodable {
            let name: String
            let grams: Double
            let calories: Double
            let protein_g: Double
            let carbs_g: Double
            let fat_g: Double
            let confidence: Double
        }
        struct Wire: Decodable {
            let items: [WireItem]
            let total_calories: Double
            let total_protein_g: Double
            let total_carbs_g: Double
            let total_fat_g: Double
            let macro_consistency_ok: Bool
            let disclaimer: String
            let source: String
        }
        var payload: [String: Any] = [:]
        if let imageBase64 { payload["imageBase64"] = imageBase64 }
        if let mealText { payload["mealText"] = mealText }
        let wire: Wire = try await post(
            path: "v1/inference/meal",
            body: payload,
            timeout: imageBase64 != nil ? Self.visionTimeout : Self.textTimeout
        )
        return MealRecognitionResult(
            items: wire.items.map {
                MealDraftItem(
                    name: $0.name,
                    grams: $0.grams,
                    calories: $0.calories,
                    proteinGrams: $0.protein_g,
                    carbsGrams: $0.carbs_g,
                    fatGrams: $0.fat_g,
                    confidence: $0.confidence
                )
            },
            totalCalories: wire.total_calories,
            totalProteinGrams: wire.total_protein_g,
            totalCarbsGrams: wire.total_carbs_g,
            totalFatGrams: wire.total_fat_g,
            macroConsistencyOK: wire.macro_consistency_ok,
            disclaimer: wire.disclaimer,
            source: try Self.decodeSource(wire.source)
        )
    }

    func postWorkoutAdvice(
        completionRate: Double,
        cueTags: [String],
        goal: String,
        mealSlot: String,
        allergens: [String],
        candidateRecipes: [(id: String, title: String, allergens: [String])]
    ) async throws -> PostWorkoutAdviceResult {
        struct Wire: Decodable {
            let coaching_summary: String
            let focus_tips: [String]
            let recommended_recipe_id: String?
            let recipe_reason: String
            let allergen_safe: Bool
            let disclaimer: String
            let source: String
        }
        let wire: Wire = try await post(
            path: "v1/inference/post-workout",
            body: [
                "completionRate": completionRate,
                "cueTags": cueTags,
                "goal": goal,
                "mealSlot": mealSlot,
                "allergens": allergens,
                "candidateRecipes": candidateRecipes.map {
                    ["id": $0.id, "title": $0.title, "allergens": $0.allergens]
                },
            ],
            timeout: Self.textTimeout
        )
        return PostWorkoutAdviceResult(
            coachingSummary: wire.coaching_summary,
            focusTips: wire.focus_tips,
            recommendedRecipeID: wire.recommended_recipe_id,
            recipeReason: wire.recipe_reason,
            allergenSafe: wire.allergen_safe,
            disclaimer: wire.disclaimer,
            source: try Self.decodeSource(wire.source)
        )
    }

    func planCoach(
        goal: String,
        weeklyFrequency: Int,
        equipmentProfile: String,
        userPrompt: String,
        allowedExerciseIDs: [String]
    ) async throws -> PlanCoachDraftResult {
        struct WireMutation: Decodable {
            let op: String
            let exercise_id: String?
            let target_sets: Int?
            let target_reps: Int?
            let weekday: Int?
            let reason: String
        }
        struct Wire: Decodable {
            let explanation: String
            let mutations: [WireMutation]
            let rejected_hallucinations: [String]
            let requires_user_confirmation: Bool
            let source: String
        }
        let wire: Wire = try await post(
            path: "v1/inference/plan-coach",
            body: [
                "goal": goal,
                "weeklyFrequency": weeklyFrequency,
                "equipmentProfile": equipmentProfile,
                "userPrompt": userPrompt,
                "allowedExerciseIds": allowedExerciseIDs,
            ],
            timeout: Self.textTimeout
        )
        let mutations = wire.mutations.compactMap { item -> PlanCoachMutation? in
            guard let op = PlanCoachMutation.Operation(rawValue: item.op) else { return nil }
            return PlanCoachMutation(
                op: op,
                exerciseID: item.exercise_id,
                targetSets: item.target_sets,
                targetReps: item.target_reps,
                weekday: item.weekday,
                reason: item.reason
            )
        }
        return PlanCoachDraftResult(
            explanation: wire.explanation,
            mutations: mutations,
            rejectedHallucinations: wire.rejected_hallucinations,
            requiresUserConfirmation: wire.requires_user_confirmation,
            source: try Self.decodeSource(wire.source)
        )
    }

    func prepCheck(imageBase64: String, userInitiated: Bool) async throws -> PrepFramingCheckResult {
        struct Wire: Decodable {
            let framing_status: String
            let tips: [String]
            let confidence: Double
            let affects_rep_count: Bool
            let source: String
        }
        let wire: Wire = try await post(
            path: "v1/inference/prep-check",
            body: ["imageBase64": imageBase64, "userInitiated": userInitiated],
            timeout: Self.visionTimeout
        )
        return PrepFramingCheckResult(
            framingStatus: wire.framing_status,
            tips: wire.tips,
            confidence: wire.confidence,
            affectsRepCount: wire.affects_rep_count,
            source: try Self.decodeSource(wire.source)
        )
    }

    private static func decodeSource(_ value: String) throws -> InferenceSourceKind {
        guard let source = InferenceSourceKind(rawValue: value) else { throw TransportError.unavailable }
        return source
    }

    private func post<T: Decodable>(
        path: String,
        body: [String: Any],
        timeout: TimeInterval
    ) async throws -> T {
        var request = URLRequest(url: baseURL.appending(path: path))
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let image = body["imageBase64"] != nil
        guard !image || allowImages, let token = await tokenProvider?(), !token.isEmpty else {
            throw TransportError.unavailable
        }
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        request.setValue(image ? "image" : "text", forHTTPHeaderField: "X-Lymma-Consent")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw TransportError.unavailable
        }
        if http.statusCode == 429 {
            throw TransportError.quotaExceeded
        }
        guard (200 ..< 300).contains(http.statusCode) else {
            throw TransportError.unavailable
        }
        return try JSONDecoder().decode(T.self, from: data)
    }
}

/// iPhone 端安全 AI 推理客户端：
/// - 一次告知持久化同意门禁（按 `AccountNamespace` 隔离）；
/// - 图像本机压缩脱敏（<= 1,024 px，剥离 GPS/EXIF）；
/// - 请求序号令牌防迟到响应覆写（重拍/切动作即丢弃旧响应）；
/// - 端侧二次硬校验（887 动作库防幻觉、过敏原硬过滤、`4P+4C+9F` 复核）与确定性离线兜底。
actor InferenceClient: PhoneInferenceClient {
    private let folder: URL
    private let transport: any InferenceRemoteTransport
    private let preprocessor: any InferenceImagePreprocessor
    private var visionGeneration: UInt64 = 0
    private var textGeneration: UInt64 = 0

    private var consentFile: URL { folder.appending(path: "inference_consent.json") }

    init(
        folder: URL = URL.applicationSupportDirectory.appending(path: "Inference"),
        transport: any InferenceRemoteTransport = OfflineInferenceTransport(),
        preprocessor: any InferenceImagePreprocessor = ImageIOPrivacyPreprocessor()
    ) {
        self.folder = folder
        self.transport = transport
        self.preprocessor = preprocessor
    }

    // MARK: - Consent & Stale Cancellation

    func consentRecord() -> InferenceConsentRecord {
        guard FileManager.default.fileExists(atPath: consentFile.path),
              let data = try? Data(contentsOf: consentFile) else {
            return InferenceConsentRecord()
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode(InferenceConsentRecord.self, from: data)) ?? InferenceConsentRecord()
    }

    func recordConsent() throws(TrainingFailure) {
        let record = InferenceConsentRecord(hasConsented: true, consentedAt: Date())
        try writeConsent(record)
    }

    func revokeConsent() throws(TrainingFailure) {
        cancelInFlightVision()
        cancelInFlightText()
        let record = InferenceConsentRecord(hasConsented: false, consentedAt: nil)
        try writeConsent(record)
    }

    func cancelInFlightVision() {
        visionGeneration &+= 1
    }

    func cancelInFlightText() {
        textGeneration &+= 1
    }

    // MARK: - 6 Inference Use Cases

    func recognizeEquipment(imageData: Data) async throws(InferenceFailure) -> EquipmentRecognitionResult {
        try requireConsent()
        let prepared = try preprocessor.prepareForInference(rawImageData: imageData)
        visionGeneration &+= 1
        let token = visionGeneration
        let allowed = ExerciseCatalog.all.map(\.id)

        let raw: EquipmentRecognitionResult
        do {
            raw = try await transport.recognizeEquipment(
                imageBase64: prepared.jpegData.base64EncodedString(),
                allowedExerciseIDs: allowed
            )
        } catch URLSessionInferenceTransport.TransportError.quotaExceeded {
            throw .quotaExceeded
        } catch {
            raw = EquipmentRecognitionResult(
                equipmentName: "哑铃",
                equipmentEnum: "dumbbell",
                candidateExerciseIDs: ["dumbbell_bicep_curl", "dumbbell_lateral_raise", "dumbbell_bench_press", "single_arm_dumbbell_row"],
                confidence: 0,
                source: .deterministicFallback
            )
        }

        guard token == visionGeneration else { throw .staleResponse }
        // 端侧强校验候选动作 ID 全部存在于本地动作库
        let verifiedIDs = raw.candidateExerciseIDs.filter { FreeExerciseCatalog.supportsForJournal($0) }
        return EquipmentRecognitionResult(
            equipmentName: raw.equipmentName,
            equipmentEnum: raw.equipmentEnum,
            candidateExerciseIDs: verifiedIDs,
            confidence: raw.confidence,
            source: raw.source
        )
    }

    func recognizeWeight(imageData: Data) async throws(InferenceFailure) -> WeightRecognitionResult {
        try requireConsent()
        let prepared = try preprocessor.prepareForInference(rawImageData: imageData)
        visionGeneration &+= 1
        let token = visionGeneration

        let result: WeightRecognitionResult
        do {
            result = try await transport.recognizeWeight(imageBase64: prepared.jpegData.base64EncodedString())
        } catch URLSessionInferenceTransport.TransportError.quotaExceeded {
            throw .quotaExceeded
        } catch {
            result = WeightRecognitionResult(
                value: nil,
                unit: "unknown",
                loadScope: "unknown",
                confidence: 0,
                source: .deterministicFallback
            )
        }
        guard token == visionGeneration else { throw .staleResponse }
        return result
    }

    func estimateMeal(imageData: Data?, mealText: String?) async throws(InferenceFailure) -> MealRecognitionResult {
        try requireConsent()
        let cleanText = mealText?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard imageData != nil || (cleanText?.isEmpty == false) else {
            throw .invalidImage
        }

        let imageB64: String?
        if let imageData {
            let prepared = try preprocessor.prepareForInference(rawImageData: imageData)
            imageB64 = prepared.jpegData.base64EncodedString()
        } else {
            imageB64 = nil
        }

        visionGeneration &+= 1
        let token = visionGeneration

        let raw: MealRecognitionResult
        do {
            raw = try await transport.estimateMeal(imageBase64: imageB64, mealText: cleanText)
        } catch URLSessionInferenceTransport.TransportError.quotaExceeded {
            throw .quotaExceeded
        } catch {
            let fallbackItem = MealDraftItem(
                name: (cleanText?.isEmpty == false ? cleanText! : "待核对餐食草稿"),
                grams: 250,
                calories: 420,
                proteinGrams: 30,
                carbsGrams: 48,
                fatGrams: 12,
                confidence: 0.35
            )
            raw = MealRecognitionResult(
                items: [fallbackItem],
                totalCalories: fallbackItem.calories,
                totalProteinGrams: fallbackItem.proteinGrams,
                totalCarbsGrams: fallbackItem.carbsGrams,
                totalFatGrams: fallbackItem.fatGrams,
                macroConsistencyOK: true,
                disclaimer: "离线估算草稿，请使用份量滑块核对后再入账。",
                source: .deterministicFallback
            )
        }

        guard token == visionGeneration else { throw .staleResponse }
        // 端侧独立复核 4P + 4C + 9F 能量一致性
        let totalCal = raw.items.reduce(0) { $0 + $1.calories }
        let totalP = raw.items.reduce(0) { $0 + $1.proteinGrams }
        let totalC = raw.items.reduce(0) { $0 + $1.carbsGrams }
        let totalF = raw.items.reduce(0) { $0 + $1.fatGrams }
        let expected = 4.0 * totalP + 4.0 * totalC + 9.0 * totalF
        let tolerance = max(40.0, totalCal * 0.22)
        let consistent = abs(totalCal - expected) <= tolerance

        return MealRecognitionResult(
            items: raw.items,
            totalCalories: (totalCal * 10).rounded() / 10,
            totalProteinGrams: (totalP * 10).rounded() / 10,
            totalCarbsGrams: (totalC * 10).rounded() / 10,
            totalFatGrams: (totalF * 10).rounded() / 10,
            macroConsistencyOK: consistent,
            disclaimer: raw.disclaimer,
            source: raw.source
        )
    }

    func postWorkoutAdvice(
        completionRate: Double,
        cueTags: [String],
        goal: FitnessGoal,
        mealSlot: MealSlot,
        preferences: DietaryPreferences
    ) async throws(InferenceFailure) -> PostWorkoutAdviceResult {
        try requireConsent()
        textGeneration &+= 1
        let token = textGeneration

        // 1. 先在本机执行不可绕过的过敏原/纯素/忌口硬过滤，生成安全候选菜谱集合
        let safeRecipes = NutritionEngine.recommendRecipes(slot: mealSlot.coreSlot, preferences: preferences, goal: goal)
        let safeIDs = Set(safeRecipes.map(\.id))
        let localFallbackRecipe = NutritionEngine.dailyRecommendation(slot: mealSlot.coreSlot, preferences: preferences, goal: goal)
        let allergenStrings = preferences.excludedAllergens.map(\.rawValue)

        let raw: PostWorkoutAdviceResult
        do {
            raw = try await transport.postWorkoutAdvice(
                completionRate: completionRate,
                cueTags: cueTags,
                goal: goal.rawValue,
                mealSlot: mealSlot.coreSlot.rawValue,
                allergens: allergenStrings,
                candidateRecipes: safeRecipes.prefix(6).map {
                    (id: $0.id, title: $0.nameZH, allergens: $0.allergens.map(\.rawValue))
                }
            )
        } catch URLSessionInferenceTransport.TransportError.quotaExceeded {
            throw .quotaExceeded
        } catch {
            return PostWorkoutAdviceResult(
                coachingSummary: "本次训练完成度约 \(Int((max(0, min(1, completionRate)) * 100).rounded()))%，已切回本机恢复与食谱建议。",
                focusTips: cueTags.isEmpty ? ["保持动作全程控制与 2 秒离心下放。"] : cueTags.prefix(2).map { "下次热身重点关注「\($0)」动作轨迹。" },
                recommendedRecipeID: localFallbackRecipe?.id,
                recipeReason: localFallbackRecipe != nil ? "已按个人忌口硬过滤并匹配当前时段推荐。" : "当前筛选条件下无匹配菜谱，已保留过敏原安全限制。",
                allergenSafe: true,
                disclaimer: "建议仅供参考，非医疗诊断。",
                source: .deterministicFallback
            )
        }

        guard token == textGeneration else { throw .staleResponse }
        // 2. 二次硬校验：AI 返回的食谱 ID 必须严格属于本机已过滤的安全候选集；若违规或幻觉，强制回退本机首选安全菜谱
        let verifiedRecipeID: String?
        let verifiedReason: String
        if let recID = raw.recommendedRecipeID, safeIDs.contains(recID) {
            verifiedRecipeID = recID
            verifiedReason = raw.recipeReason
        } else {
            verifiedRecipeID = localFallbackRecipe?.id
            verifiedReason = localFallbackRecipe != nil
                ? "已自动替换为符合个人过敏原与饮食偏好的安全菜谱。"
                : "当前无符合个人过敏原限制的候选菜谱。"
        }

        return PostWorkoutAdviceResult(
            coachingSummary: raw.coachingSummary,
            focusTips: raw.focusTips,
            recommendedRecipeID: verifiedRecipeID,
            recipeReason: verifiedReason,
            allergenSafe: true,
            disclaimer: raw.disclaimer,
            source: raw.source
        )
    }

    func planCoach(
        goal: FitnessGoal,
        weeklyFrequency: Int,
        equipmentProfile: String,
        userPrompt: String
    ) async throws(InferenceFailure) -> PlanCoachDraftResult {
        try requireConsent()
        textGeneration &+= 1
        let token = textGeneration
        let allowed = ExerciseCatalog.all.map(\.id)

        let raw: PlanCoachDraftResult
        do {
            raw = try await transport.planCoach(
                goal: goal.rawValue,
                weeklyFrequency: weeklyFrequency,
                equipmentProfile: equipmentProfile,
                userPrompt: userPrompt,
                allowedExerciseIDs: allowed
            )
        } catch URLSessionInferenceTransport.TransportError.quotaExceeded {
            throw .quotaExceeded
        } catch {
            guard token == textGeneration else { throw .staleResponse }
            let profile = TrainingProfile(goal: goal, daysPerWeek: weeklyFrequency,
                                          equipmentEnvironment: EquipmentEnvironment(rawValue: equipmentProfile) ?? .dumbbellHome)
            let plan = WorkoutPlanEngine.generateWeeklyPlan(profile: profile)
            let proposals = plan.days.flatMap { day in
                day.items.map { item in
                    PlanCoachMutation(op: .add, exerciseID: item.exerciseID, targetSets: item.targetSets,
                                      targetReps: item.targetRepsMin, weekday: day.weekday.rawValue, reason: day.title)
                }
            }
            return PlanCoachDraftResult(
                explanation: "当前离线，已根据目标和每周频率生成待确认的周计划。",
                mutations: proposals,
                rejectedHallucinations: [],
                requiresUserConfirmation: true,
                source: .deterministicFallback
            )
        }

        guard token == textGeneration else { throw .staleResponse }
        // 端侧强校验：每条非休息日改动的 exerciseID 必须存在于本地 887 动作库，拦截任何幻觉动作
        var verifiedMutations: [PlanCoachMutation] = []
        var rejected = raw.rejectedHallucinations
        for mutation in raw.mutations {
            if mutation.op == .setRestDay {
                verifiedMutations.append(mutation)
                continue
            }
            guard let eid = mutation.exerciseID, FreeExerciseCatalog.supportsForJournal(eid) else {
                if let bad = mutation.exerciseID {
                    rejected.append(bad)
                }
                continue
            }
            verifiedMutations.append(mutation)
        }

        return PlanCoachDraftResult(
            explanation: raw.explanation,
            mutations: verifiedMutations,
            rejectedHallucinations: rejected,
            requiresUserConfirmation: true,
            source: raw.source
        )
    }

    func prepCheck(imageData: Data, userInitiated: Bool) async throws(InferenceFailure) -> PrepFramingCheckResult {
        guard userInitiated else {
            throw .userActionRequired
        }
        try requireConsent()
        let prepared = try preprocessor.prepareForInference(rawImageData: imageData)
        visionGeneration &+= 1
        let token = visionGeneration

        let result: PrepFramingCheckResult
        do {
            result = try await transport.prepCheck(
                imageBase64: prepared.jpegData.base64EncodedString(),
                userInitiated: true
            )
        } catch URLSessionInferenceTransport.TransportError.quotaExceeded {
            throw .quotaExceeded
        } catch {
            result = PrepFramingCheckResult(
                framingStatus: "good",
                tips: ["建议手机距身体约 2 米、与腰胸同高并避免逆光。"],
                confidence: 0,
                affectsRepCount: false,
                source: .deterministicFallback
            )
        }
        guard token == visionGeneration else { throw .staleResponse }
        return PrepFramingCheckResult(
            framingStatus: result.framingStatus,
            tips: result.tips,
            confidence: result.confidence,
            affectsRepCount: false,
            source: result.source
        )
    }

    // MARK: - Helpers

    private func requireConsent() throws(InferenceFailure) {
        guard consentRecord().hasConsented else {
            throw .consentRequired
        }
    }

    private func writeConsent(_ record: InferenceConsentRecord) throws(TrainingFailure) {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(record)
            try data.write(to: consentFile, options: [.atomic, .completeFileProtectionUnlessOpen])
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var mutableURL = consentFile
            try? mutableURL.setResourceValues(values)
        } catch {
            throw .saveFailed
        }
    }
}
