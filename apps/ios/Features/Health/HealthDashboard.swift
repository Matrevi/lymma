import SwiftUI

struct HealthDashboard: View {
    let today: Date
    let records: [SavedSet]?
    let focus: TrainingFocus?
    @Environment(FrontendSession.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var size
    @Namespace private var dateMarker
    @State private var sheet: Sheet?
    @Binding var expanded: Bool

    private enum Sheet: String, Identifiable {
        case meal, water, energy
        var id: String { rawValue }
    }

    private var calendar: Calendar { SportDates.calendar }
    private var date: Date { calendar.startOfDay(for: session.healthDate ?? today) }
    private var current: Bool { calendar.isDate(date, inSameDayAs: today) }
    private var future: Bool { date > today }
    private var plan: DayPlan? { session.dayPlan(date, today: today, focus: focus) }

    var body: some View {
        let diary = HealthDiary(today: today, session: session, records: records)
        let day = diary.day(date)
        ScrollView {
            VStack(spacing: 14) {
                header
                ViewThatFits(in: .horizontal) {
                    week(diary)
                    ScrollViewReader { proxy in
                        ScrollView(.horizontal) { week(diary) }.scrollIndicators(.hidden)
                            .onChange(of: date, initial: true) {
                                proxy.scrollTo(date, anchor: .center)
                            }
                    }
                }
                .reservesHorizontalDrag()
                HealthMetrics(day: day, today: current) { sheet = .water }
                timeline(day)
                NavigationLink(value: PhoneRoute.healthTrends(min(date, today))) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("趋势").font(.title3.bold())
                            if session.aiPlateauAnalysisNote != nil {
                                Text("含平台期曲线")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.orange)
                                    .padding(.horizontal, 7).padding(.vertical, 2)
                                    .background(Color.orange.opacity(0.14), in: Capsule())
                            }
                            Spacer()
                            Text("近 7 天").font(.subheadline).foregroundStyle(Palette.muted)
                            Image(systemName: "chevron.right").font(.subheadline.weight(.semibold))
                        }
                        EnergyChart(days: diary.series(7, ending: date), compact: true)
                            .frame(height: 114).allowsHitTesting(false)
                            .reservesHorizontalDrag()
                    }
                    .healthGroup()
                }
                .buttonStyle(TrendTapStyle()).accessibilityLabel("健康趋势，查看每日明细")
                .accessibilityIdentifier("healthTrends")
            }
            .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 20)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Palette.homeCanvas.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .onChange(of: date) { expanded = false }
        .sensoryFeedback(.selection, trigger: date) { _, _ in session.preferences.haptics }
        .sheet(item: $sheet) { item in
            if item == .energy {
                EnergyEditor(day: today, reading: session.energy)
            } else {
                NavigationStack {
                    Group {
                        if item == .water { HydrationPlanEditor(plan: session.waterPlan) }
                        else { MealEditor(entry: MealEntry(slot: .current)) { sheet = nil } }
                    }
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("关闭", systemImage: "xmark") { sheet = nil }
                                .accessibilityIdentifier("closeFood")
                        }
                    }
                }
            }
        }
    }

    private var header: some View {
        let year = calendar.component(.year, from: date)
        let month = calendar.component(.month, from: date)
        return HStack(spacing: 10) {
            NavigationLink(value: PhoneRoute.sportCalendar(date)) {
                HStack(spacing: 5) {
                    VStack(alignment: .leading, spacing: 0) {
                        if year != calendar.component(.year, from: today) {
                            Text(String(year) + "年").font(.subheadline).foregroundStyle(Palette.muted)
                        }
                        Text("\(month)月").font(.system(.largeTitle, design: .rounded, weight: .bold))
                    }
                    Image(systemName: "chevron.down").font(.headline)
                }.frame(minHeight: 48)
            }
            .buttonStyle(.plain).accessibilityLabel("健康日历").accessibilityIdentifier("healthMonth")
            .accessibilityValue(String(year) + "年" + SportDates.dateLabel(date))
            Spacer(minLength: 0)
            NavigationLink(value: PhoneRoute.week) {
                Image(systemName: "calendar").font(.title3)
                    .frame(width: 46, height: 46).actionSurface(in: Circle(), interactive: true)
            }
            .accessibilityLabel("周计划")
            if current {
                logMenu
            } else {
                Button("今天") { session.healthDate = nil }
                    .buttonStyle(PrimaryAction(fillsWidth: false))
                    .accessibilityIdentifier("healthToday")
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private var logMenu: some View {
        Menu {
            NavigationLink(value: PhoneRoute.training) { Label("训练", systemImage: "dumbbell") }
            Button("记录餐食", systemImage: "fork.knife") { sheet = .meal }
                .accessibilityIdentifier("healthAddMeal")
            Button("运动消耗", systemImage: "flame") { sheet = .energy }
            Divider()
            Button("饮水 250 mL", systemImage: "drop") { session.food.drink(250) }
                .accessibilityIdentifier("healthWater250")
            Button("饮水 500 mL", systemImage: "drop.fill") { session.food.drink(500) }
            if session.food.hydration.hasDrink(on: today) {
                Button("撤销上次饮水", systemImage: "arrow.uturn.backward") { session.food.undoDrink() }
            }
        } label: {
            Label("记录", systemImage: "plus").font(.headline)
                .padding(.horizontal, 20).frame(minHeight: 46).foregroundStyle(Palette.ink)
                .actionSurface(tint: Palette.sun, interactive: true)
        }
        .menuOrder(.fixed)
        .accessibilityIdentifier("healthLog")
    }

    private func week(_ diary: HealthDiary) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(SportDates.week(date).enumerated()), id: \.element) { index, day in
                dayButton(diary.day(day), index: index)
            }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.27, extraBounce: 0.06), value: date)
    }

    private func dayButton(_ value: HealthDiary.Day, index: Int) -> some View {
        let day = value.date
        let active = calendar.isDate(day, inSameDayAs: date)
        let diameter: CGFloat = size >= .xxLarge ? 44 : 36
        let scheduled = session.dayPlan(day, today: today, focus: focus)
        let food = value.hasMeal || !session.food.scheduled(on: day, today: today).isEmpty
        var label = TrainingDates.homeLabel(day) + "，" + (scheduled?.displayTitle ?? "未安排")
        if value.hasTraining { label += "，有训练记录" }
        if food { label += "，有餐食" }
        return Button {
            session.healthDate = calendar.isDate(day, inSameDayAs: today) ? nil : day
        } label: {
            VStack(spacing: 4) {
                Text(SportDates.weekdays[index]).font(.subheadline.weight(.medium))
                    .foregroundStyle(Palette.muted)
                Text(String(calendar.component(.day, from: day)))
                    .font(.system(.headline, design: .rounded, weight: .semibold))
                    .foregroundStyle(active ? Palette.ink : Color.primary)
                    .fixedSize()
                    .padding(.horizontal, 4)
                    .frame(minWidth: diameter, minHeight: diameter)
                    .background {
                        if active {
                            Capsule().fill(Palette.sun)
                                .matchedGeometryEffect(id: "day", in: dateMarker)
                        }
                    }
                HStack(spacing: 3) {
                    if value.hasTraining {
                        Image(systemName: "checkmark").font(.system(size: 10, weight: .heavy))
                            .foregroundStyle(Palette.success)
                    } else if scheduled?.isRest == false {
                        Circle().fill(Palette.honey).frame(width: 6, height: 6)
                    }
                    if food { Capsule().fill(HealthMetrics.berry).frame(width: 9, height: 5) }
                }.frame(height: 10)
            }
            .frame(minWidth: 44, maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("healthDay.\(index)")
        .accessibilityLabel(label)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func timeline(_ day: HealthDiary.Day) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(future ? "当日安排" : "当天记录").font(.title3.bold())
                Spacer()
                NavigationLink(value: PhoneRoute.sportCalendar(date)) {
                    HStack(spacing: 5) {
                        Text("计划")
                        Image(systemName: "chevron.right").font(.subheadline.weight(.semibold))
                    }.frame(minHeight: 44)
                }.accessibilityIdentifier("healthPlan")
            }
            if day.events.isEmpty {
                if !future {
                    Text(records == nil ? "训练记录暂不可用" : "暂无明细").foregroundStyle(Palette.muted)
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                if let plan { Label(plan.displayTitle, systemImage: "calendar").frame(minHeight: 40) }
                ForEach(session.food.scheduled(on: date, today: today)) { meal in
                    Label(meal.slot.label + " · " + meal.dish.name, systemImage: "fork.knife").frame(minHeight: 40)
                }
                if future && plan == nil && session.food.scheduled(on: date, today: today).isEmpty {
                    Text("暂无安排").foregroundStyle(Palette.muted).frame(maxWidth: .infinity, minHeight: 48)
                }
            } else {
                ForEach(day.events.prefix(expanded ? day.events.count : 3)) { event in
                    if event.id != day.events.first?.id { Divider() }
                    eventRow(event)
                }
                if day.events.count > 3 {
                    Button(expanded ? "收起" : "查看全部 \(day.events.count) 条") {
                        withAnimation(reduceMotion ? nil : .snappy(duration: 0.26)) { expanded.toggle() }
                    }.frame(minHeight: 44)
                }
            }
        }
        .healthGroup(vertical: 8)
    }

    private func eventRow(_ event: HealthDiary.Event) -> some View {
        let layout = size >= .xxLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout())
        return layout {
            HStack(spacing: 8) {
                Image(systemName: event.meal ? "fork.knife" : "dumbbell.fill")
                    .foregroundStyle(event.meal ? HealthMetrics.berry : Palette.honey).frame(width: 22)
                Text(HydrationPlan.clock(HydrationPlan.minute(event.time)))
                    .font(.subheadline).monospacedDigit().foregroundStyle(Palette.muted)
            }
            Text(event.title).fontWeight(.medium).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
            Text(event.value).font(.subheadline.weight(.semibold)).monospacedDigit().fixedSize()
        }
        .frame(minHeight: 46).padding(.vertical, 2).accessibilityElement(children: .combine)
    }
}

/// 整张卡片都可点。手指横跨图表仍落在卡内时，拖动结束不能误打开详情。
private struct TrendTapStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .onTapGesture { configuration.trigger() }
            .accessibilityAction { configuration.trigger() }
    }
}

extension View {
    func healthGroup(vertical: CGFloat = 16) -> some View {
        padding(.horizontal, 16).padding(.vertical, vertical)
            .background(Palette.group, in: .rect(cornerRadius: 24))
    }
}
