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

struct WeatherEditor: View {
    @Environment(FrontendSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    let day: Date
    @State var weather: LocalWeather

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("天气", selection: $weather.condition) {
                        ForEach(Sky.allCases, id: \.self) { sky in
                            Label(sky.rawValue, systemImage: sky.symbol).tag(sky)
                        }
                    }.accessibilityIdentifier("skyPicker")
                    Stepper("气温 \(weather.temperature)°C", value: $weather.temperature, in: -30...45)
                    Slider(value: Binding(get: { Double(weather.temperature) },
                                          set: { weather.temperature = Int($0) }), in: -30...45, step: 1)
                        .accessibilityLabel("气温").accessibilityValue("\(weather.temperature) 摄氏度")
                }
                Section("穿着与运动") {
                    Label(weather.clothing, systemImage: "tshirt")
                    Label(weather.activity, systemImage: "figure.run")
                }
            }
            .navigationTitle("今日天气").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { session.manualWeather = (day, weather); dismiss() }
                        .accessibilityIdentifier("applyWeather")
                }
            }
        }
    }
}
