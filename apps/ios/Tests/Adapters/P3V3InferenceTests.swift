import Foundation
import Testing
import TrainingCore
@testable import LymmaPhone

private struct PassThroughPreprocessor: InferenceImagePreprocessor {
    func prepareForInference(rawImageData: Data) throws(InferenceFailure) -> PreprocessedInferenceImage {
        guard !rawImageData.isEmpty else { throw .invalidImage }
        return PreprocessedInferenceImage(jpegData: rawImageData, maxEdgePixels: 1_024, exifStripped: true)
    }
}

private actor StubInferenceTransport: InferenceRemoteTransport {
    var delayNanoseconds: UInt64 = 0
    var failOffline = false

    func setDelay(_ ns: UInt64) { delayNanoseconds = ns }
    func setOffline(_ offline: Bool) { failOffline = offline }

    private func maybeWaitAndCheckOffline() async throws {
        if delayNanoseconds > 0 {
            try? await Task.sleep(nanoseconds: delayNanoseconds)
        }
        if failOffline {
            throw OfflineInferenceTransport.OfflineError()
        }
    }

    func recognizeEquipment(imageBase64: String, allowedExerciseIDs: [String]) async throws -> EquipmentRecognitionResult {
        try await maybeWaitAndCheckOffline()
        return EquipmentRecognitionResult(
            equipmentName: "固定哑铃",
            equipmentEnum: "dumbbell",
            candidateExerciseIDs: ["dumbbell_bicep_curl", "alien_nonexistent_move"],
            confidence: 0.92,
            source: .provider
        )
    }

    func recognizeWeight(imageBase64: String) async throws -> WeightRecognitionResult {
        try await maybeWaitAndCheckOffline()
        return WeightRecognitionResult(value: 12.5, unit: "kg", loadScope: "per_hand", confidence: 0.88, source: .provider)
    }

    func estimateMeal(imageBase64: String?, mealText: String?) async throws -> MealRecognitionResult {
        try await maybeWaitAndCheckOffline()
        return MealRecognitionResult(
            items: [
                MealDraftItem(
                    name: "高蛋白沙拉",
                    grams: 200,
                    calories: 999, // 与 4*30 + 4*10 + 9*5 = 205 严重不符
                    proteinGrams: 30,
                    carbsGrams: 10,
                    fatGrams: 5,
                    confidence: 0.8
                )
            ],
            totalCalories: 999,
            totalProteinGrams: 30,
            totalCarbsGrams: 10,
            totalFatGrams: 5,
            macroConsistencyOK: true, // 端侧必须独立复核并修正为 false
            disclaimer: "估算草稿",
            source: .provider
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
        try await maybeWaitAndCheckOffline()
        return PostWorkoutAdviceResult(
            coachingSummary: "完成度出色",
            focusTips: ["保持沉肩"],
            recommendedRecipeID: "unsafe_allergen_recipe_id", // 企图返回候选集外的不安全菜谱
            recipeReason: "测试越界推荐",
            allergenSafe: true,
            disclaimer: "非医疗诊断",
            source: .provider
        )
    }

    func planCoach(
        goal: String,
        weeklyFrequency: Int,
        equipmentProfile: String,
        userPrompt: String,
        allowedExerciseIDs: [String]
    ) async throws -> PlanCoachDraftResult {
        try await maybeWaitAndCheckOffline()
        return PlanCoachDraftResult(
            explanation: "补强背部与核心",
            mutations: [
                PlanCoachMutation(op: .add, exerciseID: "single_arm_dumbbell_row", targetSets: 4, targetReps: 10, reason: "补强背部"),
                PlanCoachMutation(op: .add, exerciseID: "hallucinated_plasma_squat", targetSets: 3, targetReps: 12, reason: "幻觉动作"),
                PlanCoachMutation(op: .setRestDay, exerciseID: nil, weekday: 4, reason: "安排主动恢复"),
            ],
            rejectedHallucinations: [],
            requiresUserConfirmation: false, // 端侧强制置为 true
            source: .provider
        )
    }

    func prepCheck(imageBase64: String, userInitiated: Bool) async throws -> PrepFramingCheckResult {
        try await maybeWaitAndCheckOffline()
        return PrepFramingCheckResult(
            framingStatus: "good",
            tips: ["机位构图良好"],
            confidence: 0.9,
            affectsRepCount: true, // 端侧必须强制置为 false
            source: .provider
        )
    }
}

private func makeTempDir(_ label: String) -> URL {
    FileManager.default.temporaryDirectory
        .appending(path: "lymma-p3-\(label)-\(UUID().uuidString)")
}

@Suite("P3 V3 Inference Gateway & Client Tests")
struct P3V3InferenceTests {
    @Test("撤回授权后丢弃进行中的识图，墨驰授权不覆盖识图")
    func revokeDuringUpload() async throws {
        let dir = makeTempDir("revoke")
        defer { try? FileManager.default.removeItem(at: dir) }
        let transport = StubInferenceTransport()
        let client = InferenceClient(folder: dir, transport: transport, preprocessor: PassThroughPreprocessor())
        let jpeg = Data([0xFF, 0xD8, 0xFF, 0xD9])
        await #expect(throws: InferenceFailure.consentRequired) {
            _ = try await client.recognizeWeight(imageData: jpeg)
        }
        try await client.recordConsent()
        await transport.setDelay(120_000_000)
        let task = Task { try await client.recognizeWeight(imageData: jpeg) }
        try await Task.sleep(nanoseconds: 25_000_000)
        try await client.revokeConsent()
        await #expect(throws: InferenceFailure.staleResponse) { _ = try await task.value }
    }

    @Test("一次告知同意门禁与 prep-check 拒绝非主动帧")
    func consentGateAndUserInitiatedGuard() async throws {
        let dir = makeTempDir("consent")
        defer { try? FileManager.default.removeItem(at: dir) }

        let client = InferenceClient(
            folder: dir,
            transport: StubInferenceTransport(),
            preprocessor: PassThroughPreprocessor()
        )
        let fakeJPEG = Data([0xFF, 0xD8, 0xFF, 0xD9])

        // 未同意前发起任意推理必须被 .consentRequired 拦截
        await #expect(throws: InferenceFailure.consentRequired) {
            _ = try await client.recognizeEquipment(imageData: fakeJPEG)
        }

        // 记录一次同意后持久化生效
        try await client.recordConsent()
        #expect(await client.consentRecord().hasConsented == true)

        // prepCheck 若 userInitiated == false（例如连续视频帧）必须被 .userActionRequired 拒绝
        await #expect(throws: InferenceFailure.userActionRequired) {
            _ = try await client.prepCheck(imageData: fakeJPEG, userInitiated: false)
        }

        let prep = try await client.prepCheck(imageData: fakeJPEG, userInitiated: true)
        #expect(prep.affectsRepCount == false)
    }

    @Test("端侧强校验：器械/计划防幻觉、餐食 4P+4C+9F 复核与过敏原硬过滤")
    func localHardSafetyValidation() async throws {
        let dir = makeTempDir("safety")
        defer { try? FileManager.default.removeItem(at: dir) }

        let client = InferenceClient(
            folder: dir,
            transport: StubInferenceTransport(),
            preprocessor: PassThroughPreprocessor()
        )
        try await client.recordConsent()
        let fakeJPEG = Data([0xFF, 0xD8, 0xFF, 0xD9])

        // 1. 器械候选动作过滤幻觉 ID
        let eq = try await client.recognizeEquipment(imageData: fakeJPEG)
        #expect(eq.candidateExerciseIDs == ["dumbbell_bicep_curl"])

        // 2. 餐食端侧独立复核 4P+4C+9F 能量一致性
        let meal = try await client.estimateMeal(imageData: nil, mealText: "高蛋白沙拉")
        #expect(meal.macroConsistencyOK == false)

        // 3. 练后食谱二次过敏原硬校验：拦截越界菜谱 ID 并安全回退本机候选
        let prefs = DietaryPreferences(excludedAllergens: [.dairy])
        let expectedSafe = NutritionEngine.dailyRecommendation(slot: .dinner, preferences: prefs, goal: .muscleGain)
        let pw = try await client.postWorkoutAdvice(
            completionRate: 0.9,
            cueTags: ["沉肩"],
            goal: .muscleGain,
            mealSlot: .dinner,
            preferences: prefs
        )
        #expect(pw.allergenSafe == true)
        #expect(pw.recommendedRecipeID == expectedSafe?.id)

        // 4. 计划顾问拦截幻觉动作 ID 且强制 requiresUserConfirmation == true
        let plan = try await client.planCoach(
            goal: .muscleGain,
            weeklyFrequency: 4,
            equipmentProfile: "dumbbell",
            userPrompt: "补强背部与休息日"
        )
        #expect(plan.requiresUserConfirmation == true)
        #expect(plan.rejectedHallucinations == ["hallucinated_plasma_squat"])
        #expect(plan.mutations.count == 2)
        #expect(plan.mutations.contains { $0.exerciseID == "single_arm_dumbbell_row" })
        #expect(plan.mutations.contains { $0.op == .setRestDay && $0.weekday == 4 })
    }

    @Test("重拍/取消时丢弃迟到响应与离线无缝兜底")
    func staleResponseDiscardedAndOfflineFallback() async throws {
        let dir = makeTempDir("stale")
        defer { try? FileManager.default.removeItem(at: dir) }

        let transport = StubInferenceTransport()
        let client = InferenceClient(
            folder: dir,
            transport: transport,
            preprocessor: PassThroughPreprocessor()
        )
        try await client.recordConsent()
        let fakeJPEG = Data([0xFF, 0xD8, 0xFF, 0xD9])

        // 模拟慢请求在返回前用户点击取消/重拍，迟到响应被 .staleResponse 丢弃
        await transport.setDelay(120_000_000)
        let task = Task {
            try await client.recognizeWeight(imageData: fakeJPEG)
        }
        try? await Task.sleep(nanoseconds: 25_000_000)
        await client.cancelInFlightVision()

        await #expect(throws: InferenceFailure.staleResponse) {
            _ = try await task.value
        }

        // 离线时自动回退至确定性兜底，不崩溃
        await transport.setDelay(0)
        await transport.setOffline(true)
        let fallbackPlan = try await client.planCoach(
            goal: .muscleGain,
            weeklyFrequency: 3,
            equipmentProfile: "dumbbell",
            userPrompt: "给一套基础计划"
        )
        #expect(fallbackPlan.source == .deterministicFallback)
        #expect(fallbackPlan.requiresUserConfirmation == true)
        #expect(Set(fallbackPlan.mutations.compactMap(\.weekday)).count == 3)
    }
}
