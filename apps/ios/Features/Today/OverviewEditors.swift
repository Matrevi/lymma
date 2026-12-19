import SwiftUI

struct EnergyEditor: View {
    @Environment(FrontendSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    let day: Date
    @State private var amount: String

    init(day: Date, reading: EnergyReading) {
        self.day = day
        _amount = State(initialValue: reading.value(on: day).map(String.init) ?? "")
    }

    var body: some View {
        let calories = EnergyProgress.parse(amount, allowZero: true)
        NavigationStack {
            Form {
                Section {
                    CalorieField(text: $amount, label: "已消耗", identifier: "calorieReading")
                    if !amount.isEmpty && calories == nil {
                        FailureNotice(message: "请输入 0 到 99999 之间的整数")
                    }
                }
                Section {
                    Button("清除读数") { session.energy = .unavailable; dismiss() }
                }
            }
            .navigationTitle("今日消耗").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        if let calories { session.energy = .manual(day: day, calories: calories); dismiss() }
                    }.disabled(calories == nil).accessibilityIdentifier("applyReading")
                }
            }
        }
    }
}
