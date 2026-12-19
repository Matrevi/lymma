import SwiftUI

struct TrainingGoalsView: View {
    @Environment(FrontendSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var size
    @State private var goal: String
    @State private var draft: TrainingGoals
    @State private var first: TrainingFocus
    private let initialFocus: TrainingFocus

    init(goals: TrainingGoals, current: TrainingFocus?) {
        let focus = current ?? goals.cycle[0]
        initialFocus = focus
        _goal = State(initialValue: String(goals.calories))
        _draft = State(initialValue: goals)
        _first = State(initialValue: focus)
    }

    var body: some View {
        let calories = EnergyProgress.parse(goal, allowZero: false)
        Form {
            Section("运动目标") {
                CalorieField(text: $goal, label: "每日消耗", identifier: "calorieGoal")
                if calories == nil {
                    FailureNotice(message: "请输入 1 到 99999 之间的整数")
                }
                Stepper("每周训练 \(draft.days) 天", value: $draft.days, in: 2...6)
            }
            Section("训练循环") {
                Picker("训练分化", selection: Binding(get: { draft.split }, set: { split in
                    draft.cycle = split.stages
                    first = draft.cycle[0]
                })) {
                    ForEach(TrainingSplit.allCases, id: \.self) { item in
                        Text(item.rawValue).tag(item)
                    }
                }.adaptiveSegments(size)
                Picker("今天练", selection: $first) {
                    ForEach(draft.cycle, id: \.self) { focus in
                        Text(focus.rawValue).tag(focus)
                    }
                }.accessibilityIdentifier("startingFocus")
            }
            Section {
                ForEach(draft.cycle, id: \.self) { focus in
                    Text(focus.rawValue)
                }
                .onMove { draft.cycle.move(fromOffsets: $0, toOffset: $1) }
            } header: { Text("循环顺序") } footer: {
                Text("拖动调整顺序。每个训练日推进一次，休息日跳过，跨周继续。")
            }
        }
        .environment(\.editMode, .constant(.active))
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("训练目标")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") {
                    guard let calories, let index = draft.cycle.firstIndex(of: first) else { return }
                    draft.calories = calories
                    if first != initialFocus || draft.cycle != session.goals.cycle {
                        draft.cycle = Array(draft.cycle[index...] + draft.cycle[..<index])
                        draft.start = .now
                    }
                    session.saveGoals(draft)
                    dismiss()
                }
                .disabled(calories == nil)
                .accessibilityIdentifier("applyGoals")
            }
        }
    }
}

struct CalorieField: View {
    @Binding var text: String
    @FocusState private var editing: Bool
    let label: String
    let identifier: String

    var body: some View {
        LabeledContent(label) {
            HStack {
                TextField("数值", text: $text)
                    .keyboardType(.numberPad).multilineTextAlignment(.trailing)
                    .focused($editing)
                    .monospacedDigit().frame(minWidth: 80, minHeight: 44)
                    .accessibilityLabel(label + "大卡")
                    .accessibilityIdentifier(identifier)
                Text("大卡")
                if editing && !text.isEmpty {
                    Button { text = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.borderless).accessibilityLabel("清空数值")
                    .accessibilityIdentifier(identifier + ".clear")
                }
            }
        }
    }
}
