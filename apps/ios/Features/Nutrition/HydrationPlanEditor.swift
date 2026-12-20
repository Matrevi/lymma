import SwiftUI

struct HydrationPlanEditor: View {
    @Environment(FrontendSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var goal: String
    @State private var times: [Reminder]

    // 仅借用 DatePicker 的时分控件，避免在切换夏令时那天丢失时刻。
    private struct Reminder: Identifiable {
        let id = UUID()
        var minute: Int
        var clock: Date {
            get { Date(timeIntervalSinceReferenceDate: Double(minute * 60)) }
            set { minute = Int(newValue.timeIntervalSinceReferenceDate / 60) % 1440 }
        }
    }

    let today: Date

    init(plan: HydrationPlan, today: Date = .now) {
        self.today = today
        _goal = State(initialValue: String(plan.goal))
        _times = State(initialValue: plan.minutes.map { Reminder(minute: $0) })
    }

    private var draft: HydrationPlan? {
        guard let value = Int(goal) else { return nil }
        return HydrationPlan(goal: value, minutes: times.map(\.minute))
    }

    private func add() {
        let used = Set(times.map(\.minute))
        let start = times.last.map { ($0.minute + 120) % 1440 } ?? 480
        if let next = (0..<1440).lazy.map({ (start + $0) % 1440 }).first(where: { !used.contains($0) }) {
            times.append(Reminder(minute: next))
        }
    }

    var body: some View {
        let amount = session.food.hydration.reading(on: today, endingAt: today)
        Form {
            Section {
                HStack(spacing: 12) {
                    if let draft {
                        WaterGlass(amount: amount ?? 0, plan: draft, showsLevel: amount != nil)
                    }
                    Text("每日目标")
                    TextField("毫升", text: $goal)
                        .keyboardType(.numberPad).monospacedDigit().multilineTextAlignment(.trailing)
                        .accessibilityIdentifier("waterGoal")
                    Text("mL").foregroundStyle(Palette.muted)
                }
                if draft == nil { Text("请输入 1 到 99999 的整数").foregroundStyle(.red) }
                LabeledContent("今日已喝", value: amount.map { "\($0) mL" } ?? "—")
                    .monospacedDigit().accessibilityIdentifier("waterToday")
            }
            Section {
                ForEach($times) { $time in
                    HStack {
                        DatePicker("提醒时间", selection: $time.clock, displayedComponents: .hourAndMinute)
                            .environment(\.timeZone, .gmt)
                            .labelsHidden()
                            .accessibilityLabel("提醒时间")
                        Spacer()
                        Button(role: .destructive) {
                            let id = time.id
                            times.removeAll { $0.id == id }
                        } label: {
                            Image(systemName: "minus.circle").frame(width: 44, height: 44)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("移除 " + HydrationPlan.clock(time.minute))
                        .accessibilityIdentifier("removeWaterTime")
                    }
                }
                Button(action: add) { Label("添加时间", systemImage: "plus") }
                    .disabled(times.count >= 1440)
                    .accessibilityIdentifier("addWaterTime")
            } header: { Text("提醒时间") } footer: { Text("仅在首页显示提醒。") }
        }
        .animation(reduceMotion ? nil : .snappy, value: times.count)
        .navigationTitle("饮水计划")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("完成") {
                    guard let draft else { return }
                    session.saveWaterPlan(draft)
                    dismiss()
                }
                .accessibilityIdentifier("saveWaterPlan")
                .disabled(draft == nil)
            }
        }
    }
}
