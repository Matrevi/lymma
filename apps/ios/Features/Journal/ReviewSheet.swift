import SwiftUI
import TrainingCore

extension SetDraft: Identifiable {
    var id: UUID { setID }
}

struct ReviewSheet: View {
    let draft: SetDraft
    let journal: any PhoneJournal
    let didSave: (SavedSet) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var input: String
    @State private var saving = false
    @State private var failure: TrainingFailure?
    @State private var discarding = false

    init(draft: SetDraft, journal: any PhoneJournal, didSave: @escaping (SavedSet) -> Void) {
        self.draft = draft
        self.journal = journal
        self.didSave = didSave
        _input = State(initialValue: String(draft.detectedReps ?? 8))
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
                        ExercisePhoto(exercise: .squat)
                            .frame(width: 92, height: 92)
                            .clipShape(.rect(cornerRadius: 20))
                        Text("徒手深蹲").font(.title2.bold())
                        if let count = draft.detectedReps {
                            Text("合成示例 · 相机识别 \(count) 次").foregroundStyle(.secondary)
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
                    Button(action: save) {
                        if saving {
                            ProgressView().accessibilityLabel("正在保存")
                        } else {
                            Text(failure == nil ? "保存这一组" : "重试保存")
                        }
                    }
                    .buttonStyle(PrimaryAction())
                    .accessibilityIdentifier("saveSet")
                    .disabled(reps == nil)
                    Label("仅保存在这台 iPhone 上", systemImage: "lock").font(.footnote).foregroundStyle(Palette.muted)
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

    private func save() {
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
