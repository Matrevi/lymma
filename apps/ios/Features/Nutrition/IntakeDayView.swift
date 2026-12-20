import SwiftUI

struct IntakeBreakdown: View {
    let intake: IntakeHistory.Day
    var compact = false
    var independentOnly = false
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let portions = independentOnly ? intake.independentPortions : intake.portions
        ForEach(Array(portions.enumerated()), id: \.offset) { index, row in
            if index > 0 && !compact { Divider() }
            let layout = size >= .xxLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 5))
                : AnyLayout(HStackLayout(spacing: 10))
            layout {
                Text(row.slot.label).font(.body.weight(.medium))
                if row.name != row.slot.label {
                    Text(row.name).font(.subheadline).foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if size < .xxLarge { Spacer(minLength: 0) }
                Text(row.amount.kcal == nil ? "—" : row.amount.energy + " 大卡")
                    .monospacedDigit().fixedSize()
            }
            .frame(maxWidth: .infinity, minHeight: compact ? 35 : 44, alignment: .leading)
            .accessibilityElement(children: .combine)
        }
    }
}

struct IntakeDayView: View {
    @State var date: Date
    let today: Date
    @Environment(\.dynamicTypeSize) private var size
    @Environment(FrontendSession.self) private var session

    var body: some View {
        ScrollViewReader { proxy in
            content.onChange(of: date) {
                proxy.scrollTo("selectedIntakeDate", anchor: .top)
            }
        }
    }

    private var content: some View {
        let history = IntakeHistory(endingAt: today, food: session.food)
        let selected = history.day(date)
        let calendar = SportDates.calendar
        let days = (0..<28).compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }
        return List {
            Section {
                DatePicker("日期", selection: $date, in: ...max(date, today), displayedComponents: .date)
                    .id("selectedIntakeDate")
                LabeledContent(selected.incomplete ? "已统计摄入" : "饮食摄入",
                               value: selected.total.kcal == nil ? "—" : selected.total.energy + " 大卡")
                    .font(.headline).monospacedDigit()
                LabeledContent("饮水", value: history.water(on: date).map { "\($0) mL" } ?? "—")
                    .monospacedDigit().accessibilityIdentifier("intakeDayWater")
                if selected.portions.isEmpty {
                    Text("当天暂无餐食记录").foregroundStyle(Palette.muted)
                } else {
                    VStack(spacing: 0) { IntakeBreakdown(intake: selected) }
                }
            }
            Section("近 28 天") {
                ForEach(days, id: \.self) { day in
                    let total = history.day(day).total
                    let water = history.water(on: day)
                    let layout = size >= .xxLarge
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 3))
                        : AnyLayout(HStackLayout(spacing: 8))
                    Button { date = day } label: {
                        layout {
                            HStack(spacing: 4) {
                                Text(SportDates.dateLabel(day))
                                if calendar.isDate(day, inSameDayAs: date) {
                                    Image(systemName: "checkmark").foregroundStyle(.tint)
                                }
                            }
                            if size < .xxLarge { Spacer(minLength: 0) }
                            Text(total.kcal == nil ? "—" : total.energy + " 大卡")
                            Label(water.map { "\($0) mL" } ?? "—", systemImage: "drop.fill")
                                .font(.subheadline).foregroundStyle(Palette.muted)
                                .accessibilityLabel(water.map { "饮水 \($0) 毫升" } ?? "饮水未记录")
                        }
                        .monospacedDigit()
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("intakeDay." + SportDates.key(day))
                }
            }
        }
        .navigationTitle("摄入历史")
        .navigationBarTitleDisplayMode(.inline)
    }
}
