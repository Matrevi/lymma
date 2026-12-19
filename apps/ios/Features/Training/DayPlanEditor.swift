import SwiftUI

struct DayPlanEditor: View {
    let date: Date
    let original: DayPlan?
    @Environment(FrontendSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var size
    @State private var draft: DayPlan
    @State private var confirming = false
    @State private var failed = false

    init(date: Date, original: DayPlan?) {
        self.date = date
        self.original = original
        _draft = State(initialValue: original ?? DayPlan())
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("日程", selection: $draft.isRest) {
                        Text("训练").tag(false)
                        Text("休息").tag(true)
                    }.adaptiveSegments(size)
                    if !draft.isRest {
                        TextField("计划名称", text: $draft.title)
                            .accessibilityIdentifier("dayTitle")
                    }
                    TextField("备注", text: $draft.note, axis: .vertical).lineLimit(2...5)
                        .accessibilityIdentifier("dayNote")
                }
                if !draft.isRest { exerciseSection }
                if original != nil {
                    Button("清除当天安排", role: .destructive) { confirming = true }
                        .accessibilityIdentifier("removeDayPlan")
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(SportDates.dateLabel(date) + "计划")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }.accessibilityIdentifier("cancelDay")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        if session.saveSchedule([date: draft]) { dismiss() } else { failed = true }
                    }
                    .disabled(draft.normalized == nil).accessibilityIdentifier("saveDay")
                }
            }
            .confirmationDialog("清除这一天的安排？训练记录会保留。", isPresented: $confirming, titleVisibility: .visible) {
                Button("清除", role: .destructive) {
                    if session.clearDay(date) { dismiss() } else { failed = true }
                }
                Button("取消", role: .cancel) {}
            }
            .alert("无法保存，原计划已保留", isPresented: $failed) { Button("好", role: .cancel) {} }
        }
    }

    private var exerciseSection: some View {
        Section {
            ForEach($draft.entries) { $item in
                DisclosureGroup {
                    Stepper("\(item.sets) 组", value: $item.sets, in: 1...20)
                    Stepper("每组 \(item.reps) 次", value: $item.reps, in: 1...100)
                } label: {
                    ExerciseLabel(exercise: item.exercise, detail: "\(item.sets) 组 × \(item.reps) 次")
                }
            }
            .onDelete { draft.entries.remove(atOffsets: $0) }
            .onMove { draft.entries.move(fromOffsets: $0, toOffset: $1) }
            Menu {
                ForEach(Exercise.allCases) { exercise in
                    Button(exercise.title) {
                        draft.entries.append(PlanEntry(exercise: exercise))
                    }
                    .disabled(draft.entries.contains { $0.exercise == exercise })
                    .accessibilityIdentifier("scheduleAdd." + exercise.id)
                }
            } label: {
                Label("添加动作", systemImage: "plus")
            }.accessibilityIdentifier("scheduleAdd")
        } header: {
            HStack {
                Text("训练动作")
                Spacer()
                if !draft.entries.isEmpty { EditButton().textCase(nil) }
            }
        }
    }
}

/// 顾问只向界面提交候选。手工排课、先前采纳的安排和清除操作默认受保护。
struct WeekProposalView: View {
    @Environment(FrontendSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    let date: Date
    let today: Date
    let focus: TrainingFocus?
    let goals: TrainingGoals
    @State private var checked: Set<Date> = []
    @State private var failed = false

    private var proposals: [SportDates.Proposal] {
        SportDates.proposals(for: date, goals: goals, starting: focus)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(proposals) { item in
                        let active = checked.contains(item.date)
                        let current = session.dayPlan(item.date, today: today, focus: focus)
                        Button {
                            if active { checked.remove(item.date) } else { checked.insert(item.date) }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: active ? "checkmark.circle.fill" : "circle")
                                    .font(.title2).foregroundStyle(active ? Palette.success : Palette.muted)
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(TrainingDates.homeLabel(item.date)).font(.headline)
                                    Text(current?.displayTitle == item.plan.displayTitle ? item.plan.displayTitle :
                                         (current?.displayTitle ?? "未安排") + " → " + item.plan.displayTitle)
                                        .font(.subheadline).foregroundStyle(Palette.muted)
                                    if !item.plan.entries.isEmpty {
                                        Text(item.plan.entries.map(\.exercise.title).joined(separator: " · "))
                                            .font(.subheadline)
                                    }
                                }.multilineTextAlignment(.leading)
                            }
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(active ? .isSelected : [])
                        .accessibilityIdentifier("proposal." + SportDates.key(item.date))
                    }
                } header: {
                    Text("\(goals.split.rawValue) · 每周 \(goals.days) 天")
                } footer: {
                    Text("根据训练目标在本机编排。仅替换勾选日期的计划和备注，不改动训练记录。")
                }
            }
            .navigationTitle("智能排期").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }.accessibilityIdentifier("cancelProposal")
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button(checked.isEmpty ? "选择日期" : "采用 \(checked.count) 天的安排") {
                    let changes = proposals.filter { checked.contains($0.date) }.map { ($0.date, $0.plan) }
                    if session.saveSchedule(Dictionary(uniqueKeysWithValues: changes)) { dismiss() }
                    else { failed = true }
                }
                .buttonStyle(PrimaryAction()).disabled(checked.isEmpty)
                .accessibilityIdentifier("applyProposal")
                .padding()
            }
            .onAppear {
                checked = Set(proposals.map(\.date).filter {
                    !session.schedule.hasEdit($0) && $0 >= SportDates.calendar.startOfDay(for: today)
                })
            }
            .alert("无法保存，原计划已保留", isPresented: $failed) { Button("好", role: .cancel) {} }
        }
    }
}
