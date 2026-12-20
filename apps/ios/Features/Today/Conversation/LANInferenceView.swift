#if DEBUG
import PhotosUI
import SwiftUI

/// 显式联测只使用本人输入、选择的合成图片和页面上列出的固定参数。
struct LANInferenceView: View {
    private enum Purpose: String, CaseIterable {
        case meal = "餐食估算"
        case plan = "计划建议"
        case workout = "练后建议"
        case equipment = "器械识别"
        case weight = "重量读数"
        case framing = "构图核对"
        var needsImage: Bool { self == .equipment || self == .weight || self == .framing }
    }

    let connection: LANConnection
    let vision: Bool
    @State private var purpose = Purpose.meal
    @State private var prompt = ""
    @State private var photo: PhotosPickerItem?
    @State private var consent = false
    @State private var result = ""
    @State private var task: Task<Void, Never>?
    @State private var generation = UUID()

    private var canSubmit: Bool {
        if purpose.needsImage { return vision && photo != nil }
        if purpose == .workout { return true }
        return !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (purpose == .meal && photo != nil)
    }

    var body: some View {
        Form {
            Section("独立授权") {
                Picker("用途", selection: $purpose) {
                    ForEach(Purpose.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                if purpose == .plan || purpose == .meal {
                    TextField(purpose == .meal ? "例如一份鸡蛋" : "输入合成训练问题", text: $prompt)
                }
                if purpose == .plan { Text("示例目标为增肌，每周四练，使用哑铃。") }
                if purpose == .workout { Text("示例目标为增肌，训练完成度 80%，餐次为晚餐。") }
                if purpose.needsImage || purpose == .meal {
                    if vision {
                        PhotosPicker("选择合成图片", selection: $photo, matching: .images)
                        if photo != nil { Button("移除图片") { photo = nil } }
                    } else {
                        Text("识图暂不可用，仍可在原页面手填。")
                    }
                }
                Text("只用合成内容。提交后，Lymma 可将本次文字、示例参数或所选脱敏图片发给外部模型。结果仅供核对，不写入日记。")
                Toggle("允许本次" + purpose.rawValue + (photo == nil ? "" : "并发送所选图片"), isOn: $consent)
                    .disabled(!canSubmit)
                Button("提交") { submit() }.disabled(!canSubmit || !consent || task != nil)
                if task != nil { Button("取消请求") { cancel() } }
            }
            if !result.isEmpty {
                Section("待核对草稿") { TextEditor(text: $result).frame(minHeight: 120) }
            }
        }
        .navigationTitle("文字与图片推理")
        .onChange(of: consent) { if !consent { cancel() } }
        .onChange(of: purpose) { cancel(); prompt = ""; photo = nil; result = "" }
        .onChange(of: photo) { cancel(); result = "" }
        .onChange(of: prompt) { cancel(); result = "" }
        .onDisappear { cancel() }
    }

    private func cancel() {
        generation = UUID()
        task?.cancel()
        task = nil
        consent = false
    }

    private func submit() {
        guard task == nil, consent, canSubmit else { return }
        let version = generation
        task = Task {
            defer { if version == generation { task = nil; consent = false } }
            do {
                let image = try await photo?.loadTransferable(type: Data.self)
                if photo != nil && image == nil { throw InferenceFailure.invalidImage }
                let jpeg = try image.map { try ImageIOPrivacyPreprocessor().prepareForInference(rawImageData: $0).jpegData }
                try Task.checkCancellation()
                guard version == generation, consent else { return }
                let api = URLSessionInferenceTransport(baseURL: connection.url,
                    tokenProvider: { await connection.token() }, session: connection.client, allowImages: vision && consent)
                let (source, draft) = try await query(api, image: jpeg?.base64EncodedString())
                guard version == generation, !Task.isCancelled else { return }
                if source == .deterministicFallback && image != nil {
                    result = "尚未识别图片，请手填。"
                } else {
                    result = draft
                }
            } catch {
                if version == generation { result = "未收到有效结果，可继续手填。" }
            }
        }
    }

    private func query(_ api: URLSessionInferenceTransport, image: String?) async throws -> (InferenceSourceKind, String) {
        let exercises = ["dumbbell_bicep_curl", "single_arm_dumbbell_row"]
        switch purpose {
        case .meal:
            let reply = try await api.estimateMeal(imageBase64: image, mealText: prompt)
            return (reply.source, reply.totalCalories.formatted() + " 千卡。请核对份量。")
        case .plan:
            let reply = try await api.planCoach(goal: "muscle_gain", weeklyFrequency: 4,
                equipmentProfile: "dumbbell", userPrompt: prompt, allowedExerciseIDs: exercises)
            return (reply.source, reply.explanation)
        case .workout:
            let reply = try await api.postWorkoutAdvice(completionRate: 0.8, cueTags: [], goal: "muscle_gain",
                mealSlot: "dinner", allergens: [], candidateRecipes: [])
            return (reply.source, reply.coachingSummary)
        case .equipment:
            guard let image else { throw InferenceFailure.invalidImage }
            let reply = try await api.recognizeEquipment(imageBase64: image, allowedExerciseIDs: exercises)
            return (reply.source, reply.equipmentName)
        case .weight:
            guard let image else { throw InferenceFailure.invalidImage }
            let reply = try await api.recognizeWeight(imageBase64: image)
            return (reply.source, reply.value.map { $0.formatted() + " " + reply.unit } ?? "未读到数值，请手填。")
        case .framing:
            guard let image else { throw InferenceFailure.invalidImage }
            let reply = try await api.prepCheck(imageBase64: image, userInitiated: true)
            return (reply.source, reply.tips.joined(separator: " "))
        }
    }
}
#endif
