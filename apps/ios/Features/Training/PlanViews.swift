import SwiftUI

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
                            HStack {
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
    }
}
