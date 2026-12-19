import SwiftUI
import TrainingCore

struct ReviewRequest: Identifiable {
    let exercise: Exercise
    var draft: SetDraft?
    var isWristCandidate = false
    var id: Exercise { exercise }
}

struct ReviewSheet: View {
    let request: ReviewRequest
    let journal: any PhoneJournal
    let didSave: (SavedSet) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var input: String
    @State private var saving = false
    @State private var failure: TrainingFailure?
    @State private var discarding = false

    init(request: ReviewRequest, journal: any PhoneJournal, didSave: @escaping (SavedSet) -> Void) {
        self.request = request
        self.journal = journal
        self.didSave = didSave
        _input = State(initialValue: String(request.draft?.detectedReps ?? 8))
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
                        if let count = request.draft?.detectedReps {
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
                    if let failure {
                        FailureNotice(message: failure == .damagedStore
                            ? "未保存，日记无法读取，原文件已保留。"
                            : "未保存，次数已保留，请重试。")
                            .accessibilityIdentifier("saveError")
                    }
                    if let draft = request.draft {
                        Button { save(draft) } label: {
                            if saving {
                                ProgressView().accessibilityLabel("正在保存")
                            } else {
                                Text(failure == nil ? "保存这一组" : "重试保存")
                            }
                        }
                        .buttonStyle(PrimaryAction())
                        .accessibilityIdentifier("saveSet")
                        .disabled(reps == nil)
                        Label(draft.sessionID == nil ? "仅保存在这台 iPhone 上" : "保存后加入已关联手表的同步队列", systemImage: "lock").font(.footnote).foregroundStyle(Palette.muted)
                    } else {
                        Text("本次核对不会写入日记。").foregroundStyle(Palette.muted)
                        Button("完成核对") { dismiss() }
                            .buttonStyle(PrimaryAction())
                            .accessibilityIdentifier("finishPreview")
                            .disabled(reps == nil)
                    }
                }
                .padding(20)
                .disabled(saving)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Palette.canvas)
            .navigationTitle("核对次数")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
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
