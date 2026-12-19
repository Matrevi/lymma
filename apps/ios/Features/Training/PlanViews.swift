import SwiftUI

struct CartView: View {
    @Environment(FrontendSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date.now
    @State private var ignored = false
    @State private var confirmReplacement = false
    @State private var failed = false

    var body: some View {
        @Bindable var session = session
        Form {
            DatePicker("训练日", selection: $date, displayedComponents: .date)
            Section {
                ForEach($session.cart.entries) { $item in
                    DisclosureGroup {
                        Stepper("\(item.sets) 组", value: $item.sets, in: 1...20)
                        Stepper("每组 \(item.reps) 次", value: $item.reps, in: 1...100)
                    } label: {
                        ExerciseLabel(exercise: item.exercise, detail: "\(item.sets) 组 × \(item.reps) 次")
                    }
                }
                .onMove {
                    session.cart.entries.move(fromOffsets: $0, toOffset: $1)
                    session.syncCartToPlanStore()
                }
                .onDelete {
                    session.cart.entries.remove(atOffsets: $0)
                    session.syncCartToPlanStore()
                }
                Menu {
                    ForEach(Exercise.allCases) { exercise in
                        Button(exercise.title) {
                            session.cart.add(exercise)
                            session.syncCartToPlanStore()
                        }
                            .disabled(session.cart.entries.contains { $0.exercise == exercise })
                    }
                } label: { Label("添加动作", systemImage: "plus") }
            } header: {
                Text("\(session.cart.entries.count) 个动作 · \(session.cart.entries.reduce(0) { $0 + $1.sets }) 组")
            } footer: {
                Text("保存后会更新当天的安排，已完成的训练记录不受影响。")
            }
            if session.cart.suggestsPressFirst && !ignored {
                Section("计划建议") {
                    Text("弯举在卧推之前。建议先练卧推，再做弯举。")
                    Button("采纳") {
                        session.cart.prioritizePress()
                        session.syncCartToPlanStore()
                    }
                        .accessibilityIdentifier("acceptOrder")
                    Button("忽略") { ignored = true }
                }
            }
            if let first = session.cart.entries.first {
                Section {
                    Button("保存到周计划") {
                        if session.dayPlan(date, focus: session.goals.cycle.first) != nil {
                            confirmReplacement = true
                        } else { save() }
                    }
                    .buttonStyle(PrimaryAction())
                    .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                    NavigationLink("从\(first.exercise.title)开始", value: PhoneRoute.preparation(first))
                }
            }
        }
        .navigationTitle("训练计划车")
        .toolbar { EditButton() }
        .task { await session.reloadCartFromPlanStore() }
        .onDisappear { session.syncCartToPlanStore() }
        .confirmationDialog("替换这一天的计划？", isPresented: $confirmReplacement, titleVisibility: .visible) {
            Button("替换计划") { save() }
            Button("取消", role: .cancel) {}
        }
        .alert("无法保存，请检查本机计划", isPresented: $failed) {
            Button("好", role: .cancel) {}
        }
    }

    private func save() {
        if session.saveSchedule([date: DayPlan(entries: session.cart.entries)]) { dismiss() }
        else { failed = true }
    }
}

struct WeeklyPlanView: View {
    @Environment(FrontendSession.self) private var session
    @Environment(\.dynamicTypeSize) private var type
    @State private var showEnergy = false
    @State private var date: Date
    @Binding private var records: [SavedSet]?
    init(day: Date, records: Binding<[SavedSet]?>) {
        _date = State(initialValue: day)
        _records = records
    }

    var body: some View {
        let focus = records.map { WeekProgress($0, on: .now, goals: session.goals).focus }
        List {
            Section {
                NavigationLink(value: PhoneRoute.goals) {
                    VStack(alignment: .leading, spacing: 5) {
                        Label("训练目标", systemImage: "target").font(.headline)
                        Text("每天 \(session.goals.calories) 大卡 · 每周 \(session.goals.days) 天 · \(session.goals.split.rawValue)")
                            .font(.subheadline).foregroundStyle(Palette.muted)
                    }
                }.accessibilityIdentifier("weekGoals")
                Button { showEnergy = true } label: {
                    LabeledContent {
                        Text(session.energy.value(on: .now).map { "\($0) 大卡" } ?? "—")
                            .monospacedDigit()
                    } label: {
                        Label("今日消耗", systemImage: "flame")
                    }
                }
                .accessibilityIdentifier("editEnergy")
            }
            DatePicker("选择日期", selection: $date, displayedComponents: .date)
            ForEach(TrainingDates.days(in: TrainingDates.week(date)), id: \.self) { day in
                let plan = session.dayPlan(day, focus: focus)
                let entries = plan?.entries ?? []
                Section {
                    NavigationLink(value: PhoneRoute.sportCalendar(day)) {
                        Text(plan?.displayTitle ?? "未安排").font(.headline)
                    }
                    if !entries.isEmpty {
                        ForEach(entries) { item in
                            NavigationLink(value: PhoneRoute.preparation(item)) {
                                Text(item.exercise.title)
                                Spacer()
                                Text("\(item.sets) 组 × \(item.reps) 次").foregroundStyle(Palette.muted)
                            }
                        }
                    }
                } header: {
                    Text(day, format: .dateTime.month().day().weekday(.wide))
                }
            }
        }
        .navigationTitle("周计划")
        .sheet(isPresented: $showEnergy) {
            EnergyEditor(day: .now, reading: session.energy)
                .presentationDetents(type.isAccessibilitySize ? [.large] : [.medium, .large])
        }
        .toolbar {
            NavigationLink(value: PhoneRoute.cart) { Label("训练计划车", systemImage: "bag") }
        }
    }
}
