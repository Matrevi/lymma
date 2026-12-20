import SwiftUI

struct EnergyEditor: View {
    @Environment(FrontendSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    // 跨午夜或切回应用时，保留打开表单时的日期，避免把草稿写到下一天。
    @State private var day: HealthDiary.Day
    @State private var amount: String
    @State private var saveFailed = false

    init(day: HealthDiary.Day) {
        _day = State(initialValue: day)
        _amount = State(initialValue: day.additionalEnergy.map(String.init) ?? "")
    }

    var body: some View {
        let calories = EnergyProgress.parse(amount, allowZero: true)
        NavigationStack {
            Form {
                if session.additionalEnergyUnavailable {
                    Section {
                        FailureNotice(message: "暂时无法读取额外运动，请稍后重试。")
                        Button("重试", action: retryReading)
                            .accessibilityIdentifier("retryReading")
                    }
                } else {
                    Section {
                        if let watch = day.watchEnergy {
                            LabeledContent("手表消耗", value: "\(watch) 大卡")
                        }
                        CalorieField(text: $amount, label: "额外运动小计", identifier: "calorieReading")
                        if !amount.isEmpty && calories == nil {
                            FailureNotice(message: "请输入 0 到 99999 之间的整数")
                        }
                        if saveFailed {
                            FailureNotice(message: "额外运动未保存，请重试。")
                        }
                    } header: {
                        Text(SportDates.dateLabel(day.date))
                    } footer: {
                        Text("只填手表没有记录的运动消耗。多次运动请填当天小计，保存后会与手表消耗相加。")
                    }
                    if session.additionalEnergy(on: day.date) != nil {
                        Section {
                            Button("清除额外运动", role: .destructive) { save(nil) }
                                .accessibilityIdentifier("clearReading")
                        } footer: {
                            Text("只清除当天手填的消耗，保留手表记录。")
                        }
                    }
                }
            }
            .onAppear {
                if session.additionalEnergyUnavailable { retryReading() }
            }
            .navigationTitle("额外运动").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        if let calories { save(calories) }
                    }
                    .disabled(calories == nil || session.additionalEnergyUnavailable)
                    .accessibilityIdentifier("applyReading")
                }
            }
        }
    }

    private func retryReading() {
        guard session.reloadAdditionalEnergy(), !saveFailed else { return }
        amount = session.additionalEnergy(on: day.date).map(String.init) ?? ""
    }

    private func save(_ calories: Int?) {
        if session.saveAdditionalEnergy(calories, on: day.date) {
            dismiss()
        } else {
            saveFailed = true
        }
    }
}
