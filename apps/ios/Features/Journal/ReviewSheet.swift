import SwiftUI
import TrainingCore

struct ReviewRequest: Identifiable {
    let exercise: Exercise
    let draft: SetDraft
    var isWristCandidate = false
    var id: UUID { draft.setID }
}

struct ReviewSheet: View {
    let request: ReviewRequest
    let journal: any PhoneJournal
    let lastSet: Bool
    let resume: (() -> Void)?
    let endWorkout: CameraWorkoutEndButton?
    let didSave: (SavedSet) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var input: String
    @State private var saving = false
    @State private var failure: TrainingFailure?
    @State private var discarding = false

    init(request: ReviewRequest, journal: any PhoneJournal, lastSet: Bool = false, resume: (() -> Void)? = nil,
         endWorkout: CameraWorkoutEndButton? = nil, didSave: @escaping (SavedSet) -> Void) {
        self.request = request
        self.journal = journal
        self.lastSet = lastSet
        self.resume = resume
        self.endWorkout = endWorkout
        self.didSave = didSave
        _input = State(initialValue: request.draft.detectedReps.map(String.init) ?? "")
    }

    private var reps: Int? {
        guard !input.isEmpty, input.allSatisfy(\.isNumber), let number = Int(input), number > 0 else { return nil }
        return number
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    VStack(spacing: 8) {
                        ExercisePhoto(exercise: request.exercise)
                            .frame(width: 92, height: 92)
                            .clipShape(.rect(cornerRadius: 20))
                        Text(request.exercise.title).font(.title2.bold())
                        if let count = request.draft.detectedReps {
                            Text(request.isWristCandidate ? "手表候选 \(count) 次" : "相机识别 \(count) 次").foregroundStyle(.secondary)
                        }
                    }
                    VStack(spacing: 12) {
                        Text("实际完成次数").font(.headline)
                        RepInput(input: $input)
                        if reps == nil { Text("请输入大于零的整数").font(.footnote) }
                    }
                    .padding(20)
                    .background(Palette.group, in: RoundedRectangle(cornerRadius: 20))
                    if let cameraReview = request.draft.cameraReview {
                        cameraReviewSummary(cameraReview)
                    }
                    if let resume {
                        Button("继续本组") { resume(); dismiss() }.frame(minHeight: 44)
                    }
                    if let failure {
                        FailureNotice(message: failure == .damagedStore
                            ? "未保存，日记无法读取，原文件已保留。"
                            : "未保存，次数已保留，请重试。")
                            .accessibilityIdentifier("saveError")
                    }
                    Button { save(request.draft) } label: {
                        if saving {
                            ProgressView().accessibilityLabel("正在保存")
                        } else {
                            Text(failure == nil ? "保存这一组" : "重试保存")
                        }
                    }
                    .buttonStyle(PrimaryAction())
                    .accessibilityIdentifier("saveSet")
                    .disabled(reps == nil)
                    Label(request.draft.sessionID == nil ? "仅保存在这台 iPhone 上" : "保存后加入已关联手表的同步队列", systemImage: "lock").font(.footnote).foregroundStyle(Palette.muted)
                }
                .padding(20)
                .disabled(saving)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Palette.canvas)
            .navigationTitle(lastSet ? "核对最后一组" : "核对次数")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let endWorkout {
                    ToolbarItem(placement: .primaryAction) {
                        endWorkout.disabled(saving)
                    }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { discarding = true }.disabled(saving)
                        .confirmationDialog("放弃这一组？", isPresented: $discarding, titleVisibility: .visible) {
                            Button("放弃记录", role: .destructive) { dismiss() }
                            Button("继续核对", role: .cancel) {}
                        }
                }
            }
        }
        .interactiveDismissDisabled()
    }

    private func cameraReviewSummary(_ review: CameraSetReview) -> some View {
        let averageUp = review.evaluated > 0 ? review.concentricSeconds / Double(review.evaluated) : 0
        let averageDown = review.evaluated > 0 ? review.eccentricSeconds / Double(review.evaluated) : 0
        return VStack(alignment: .leading, spacing: 8) {
            Label(
                "2D 骨架检测完成 · \(review.evaluated) 次，姿势正确",
                systemImage: "checkmark.circle.fill"
            )
            .font(.subheadline.weight(.semibold))
            .accessibilityIdentifier("reviewCameraSummary")
            if averageUp > 0 && averageDown > 0 {
                Text("平均向心 \(averageUp, specifier: "%.1f") 秒 · 离心 \(averageDown, specifier: "%.1f") 秒")
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(Palette.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Palette.group, in: RoundedRectangle(cornerRadius: 16))
    }

    private func save(_ draft: SetDraft) {
        guard !saving, let reps else { return }
        saving = true
        Task {
            do {
                let saved = try await journal.confirm(draft, reps: reps, expectedRevision: 0)
                didSave(saved)
                dismiss()
            } catch {
                failure = error as? TrainingFailure ?? .saveFailed
                saving = false
            }
        }
    }
}
