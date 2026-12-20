import SwiftUI

struct SportCalendarView: View {
    let today: Date
    let records: [SavedSet]?
    let focus: TrainingFocus?
    @Environment(FrontendSession.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var size
    @State private var selection: Date
    @State private var choosingMonth = false
    @State private var year: Int
    @State private var editing = false
    @State private var proposing = false
    @State private var planningMeals = false

    init(date: Date, today: Date, records: [SavedSet]?, focus: TrainingFocus?) {
        self.today = today
        self.records = records
        self.focus = focus
        _selection = State(initialValue: SportDates.calendar.startOfDay(for: date))
        _year = State(initialValue: SportDates.calendar.component(.year, from: date))
    }

    private var calendar: Calendar { SportDates.calendar }
    private var monthNumber: Int { calendar.component(.month, from: selection) }
    private var yearNumber: Int { calendar.component(.year, from: selection) }
    private var monthTitle: String { "\(yearNumber)年\(monthNumber)月" }
    private var plan: DayPlan? { session.dayPlan(selection, today: today, focus: focus) }
    private var animation: Animation? { reduceMotion ? nil : .snappy(duration: 0.29) }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 14) {
                    monthHeader.id("monthHeader")
                    VStack(spacing: 14) {
                        monthGrid(proxy)
                        detail.id("dayDetail")
                    }
                    .opacity(choosingMonth ? 0.32 : 1)
                    .allowsHitTesting(!choosingMonth)
                    .accessibilityHidden(choosingMonth)
                    .overlay(alignment: .top) {
                        // 遮罩覆盖整个内容，选择面只从标题下方展开，避免被长列表推到屏幕外。
                        ZStack(alignment: .top) {
                            if choosingMonth {
                                Color.clear.contentShape(Rectangle()).onTapGesture {
                                    withAnimation(animation) { choosingMonth = false }
                                }
                                .accessibilityHidden(true)
                                .transition(.identity)
                                monthChooser
                                    .transition(reduceMotion ? .identity : .opacity.combined(with: .scale(scale: 0.94, anchor: .topLeading)))
                            }
                        }
                        .allowsHitTesting(choosingMonth)
                        .accessibilityHidden(!choosingMonth)
                    }
                }
                .padding(.horizontal, 14).padding(.top, 6).padding(.bottom, 12)
            }
            .background(Palette.homeCanvas.ignoresSafeArea())
            .navigationTitle("健康日历")
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        session.conversation.askMochi("帮我把本周训练排进健康日历")
                    } label: {
                        Label("墨驰排期", systemImage: "sparkles")
                    }
                    .accessibilityIdentifier("calendarAskMochi")
                    Button("今天") {
                        select(today)
                        proxy.scrollTo("monthHeader", anchor: .top)
                    }.accessibilityIdentifier("calendarToday")
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !choosingMonth { actions }
            }
        }
        .sheet(isPresented: $editing) { DayPlanEditor(date: selection, original: plan) }
        .sheet(isPresented: $planningMeals) {
            NavigationStack {
                MealPlanner(servings: session.preferences.servings)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("关闭", systemImage: "xmark") { planningMeals = false }
                        }
                    }
            }
        }
        .sheet(isPresented: $proposing) {
            WeekProposalView(date: selection, today: today, focus: focus, goals: session.goals)
        }
        .task {
            await session.reloadCalendarFromPlanStore()
            await session.reloadMealsFromNutritionStore(today: today)
        }
        .sensoryFeedback(.selection, trigger: selection) { _, _ in session.preferences.haptics }
    }

    private func select(_ day: Date) {
        session.healthDate = calendar.isDate(day, inSameDayAs: today) ? nil : calendar.startOfDay(for: day)
        // 切换月份时直接换日期和热区，避免新旧网格交叠时点击到上个月的同名日格。
        let sameMonth = calendar.isDate(day, equalTo: selection, toGranularity: .month)
        withAnimation(sameMonth ? animation : nil) {
            selection = calendar.startOfDay(for: day)
        }
        withAnimation(animation) { choosingMonth = false }
    }

    private var monthHeader: some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
        return layout {
            Button {
                year = yearNumber
                withAnimation(animation) { choosingMonth.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Text(monthTitle).font(.system(.title2, design: .rounded, weight: .bold))
                        .contentTransition(reduceMotion ? .identity : .numericText())
                        .animation(animation, value: monthTitle)
                    Image(systemName: "chevron.down").font(.subheadline.bold())
                        .rotationEffect(.degrees(choosingMonth ? 180 : 0))
                }
                .frame(minHeight: 48)
            }
            .accessibilityIdentifier("chooseMonth")
            .accessibilityValue(choosingMonth ? "已展开" : "已收起")
            if !size.isAccessibilitySize { Spacer(minLength: 0) }
            if !choosingMonth {
                HStack(spacing: 0) {
                    Button { select(SportDates.shift(selection, months: -1)) } label: {
                        Image(systemName: "chevron.left").frame(width: 48, height: 46)
                    }
                    .disabled(yearNumber == 1 && monthNumber == 1)
                    .accessibilityLabel("上个月").accessibilityIdentifier("previousMonth")
                    Divider().frame(height: 18)
                    Button { select(SportDates.shift(selection, months: 1)) } label: {
                        Image(systemName: "chevron.right").frame(width: 48, height: 46)
                    }
                    .disabled(yearNumber == 9999 && monthNumber == 12)
                    .accessibilityLabel("下个月").accessibilityIdentifier("nextMonth")
                }
                .font(.headline).actionSurface()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4).buttonStyle(.plain)
    }

    private var monthChooser: some View {
        VStack(spacing: 16) {
            Stepper(value: $year, in: 1...9999) {
                Text(verbatim: "\(year)年").font(.title3.bold()).monospacedDigit()
                    .contentTransition(reduceMotion ? .identity : .numericText(value: Double(year)))
                    .animation(animation, value: year)
            }.accessibilityIdentifier("calendarYear")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: size.isAccessibilitySize ? 2 : 3)) {
                ForEach(1...12, id: \.self) { month in
                    let active = month == monthNumber && yearNumber == year
                    Button {
                        select(SportDates.shift(selection, months: (year - yearNumber) * 12 + month - monthNumber))
                    } label: {
                        HStack(spacing: 4) {
                            if active { Image(systemName: "checkmark").font(.footnote.bold()) }
                            Text("\(month)月")
                        }
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .foregroundStyle(active ? Palette.ink : Color.primary)
                        .background(active ? Palette.sun : .clear, in: Capsule())
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(active ? .isSelected : [])
                    .accessibilityIdentifier("month.\(month)")
                }
            }
        }
        .padding(16).actionSurface(in: .rect(cornerRadius: 26))
    }

    @ViewBuilder private func monthGrid(_ proxy: ScrollViewProxy) -> some View {
        let slots = SportDates.month(selection)
        let trained = SportHistory.confirmedDays(records, today: today, calendar: calendar)
        if size >= .xxLarge {
            VStack(spacing: 6) {
                ForEach(slots.compactMap { $0 }, id: \.self) { day in
                    cell(day, trained: trained.contains(day), large: true, proxy: proxy)
                }
            }
        } else {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 5) {
                ForEach(SportDates.weekdays, id: \.self) { weekday in
                    Text(weekday).font(.subheadline.weight(.semibold)).frame(height: 26)
                        .foregroundStyle(Palette.muted)
                }
                ForEach(slots.indices, id: \.self) { index in
                    if let day = slots[index] {
                        cell(day, trained: trained.contains(day), large: false, proxy: proxy)
                    } else {
                        Color.clear.accessibilityHidden(true)
                    }
                }
            }
        }
    }

    private func cell(_ day: Date, trained: Bool, large: Bool, proxy: ScrollViewProxy) -> some View {
        let dayPlan = session.dayPlan(day, today: today, focus: focus)
        let meal = session.food.entries.contains { calendar.isDate($0.recordedAt, inSameDayAs: day) } ||
            !session.food.scheduled(on: day, today: today).isEmpty
        let active = selection == day
        let current = calendar.isDate(day, inSameDayAs: today)
        let number = calendar.component(.day, from: day)
        let layout = large ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(spacing: 3))
        return Button {
            select(day)
            if large { withAnimation(animation) { proxy.scrollTo("dayDetail", anchor: .top) } }
        } label: {
            layout {
                Text(large ? TrainingDates.homeLabel(day) : String(number))
                    .font(.system(.headline, design: .rounded, weight: .bold)).monospacedDigit()
                if large { Spacer() }
                Text(large ? dayPlan?.displayTitle ?? "未安排" : dayPlan?.shortTitle ?? " ")
                    .font(large ? .body : .caption.weight(.medium))
                    .foregroundStyle(active ? Palette.ink : dayPlan?.isRest == true ? Palette.muted : Color.primary)
                HStack(spacing: 4) {
                    if trained {
                        Image(systemName: "checkmark").font(.system(size: 10, weight: .heavy))
                            .foregroundStyle(active ? Palette.ink : Palette.success)
                    } else if dayPlan?.isRest == false {
                        Circle().fill(active ? Palette.ink : Palette.honey).frame(width: 6, height: 6)
                    }
                    if meal {
                        Capsule().fill(active ? Palette.ink : HealthMetrics.berry).frame(width: 9, height: 5)
                    }
                }.frame(height: 8)
            }
            .foregroundStyle(active ? Palette.ink : Color.primary)
            .padding(large ? 12 : 0)
            .frame(maxWidth: .infinity, minHeight: 66)
            .background(active ? Palette.sun : Palette.group, in: .rect(cornerRadius: 11))
            .overlay {
                if current && !active { RoundedRectangle(cornerRadius: 11).strokeBorder(Palette.honey, lineWidth: 2) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel((current ? "今天，" : "") + TrainingDates.homeLabel(day) + "，" +
                            (dayPlan?.displayTitle ?? "未安排") + (trained ? "，有训练记录" : "") +
                            (meal ? "，有餐食" : ""))
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier("calendarDay.\(number)")
    }

    private var detail: some View {
        let diary = HealthDiary(today: today, session: session, records: nil)
        let intake = diary.intakeHistory.day(selection)
        let day = diary.day(selection)
        let energy = day.energy
        let total = energy.map { "\($0) 大卡" }
        let meals = session.food.entries.filter { calendar.isDate($0.recordedAt, inSameDayAs: selection) }
        let plans = session.food.scheduled(on: selection, today: today)
        let offset = calendar.dateComponents([.day], from: calendar.startOfDay(for: today), to: selection).day ?? -1
        return VStack(alignment: .leading, spacing: 0) {
            Button { editing = true } label: {
                HStack(spacing: 8) {
                    Text(plan?.displayTitle ?? "未安排").font(.title2.bold()).multilineTextAlignment(.leading)
                    Image(systemName: "pencil").font(.body)
                    Spacer(minLength: 4)
                    Text(SportDates.dateLabel(selection)).font(.subheadline).foregroundStyle(Palette.muted)
                }
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityIdentifier("calendarDayTitle")
            LabeledContent("运动消耗", value: total ?? "—")
                .monospacedDigit().padding(.vertical, 6)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("运动消耗").accessibilityValue(total ?? "暂无读数")
                .accessibilityIdentifier("calendarEnergy")
            LabeledContent("饮水", value: day.water.map { "\($0) mL" } ?? "—")
                .monospacedDigit().padding(.vertical, 6).accessibilityIdentifier("calendarWater")
            if let plan {
                if !plan.note.isEmpty {
                    Text(plan.note).foregroundStyle(Palette.muted).padding(.bottom, 10)
                }
                ForEach(plan.entries) { entry in
                    Divider()
                    LabeledContent(entry.exercise.title, value: "\(entry.sets) 组 × \(entry.reps) 次")
                        .monospacedDigit().frame(minHeight: 44)
                }
            }
            if !intake.portions.isEmpty || !plans.isEmpty || (0..<7).contains(offset) {
                Divider()
                HStack {
                    Label("饮食", systemImage: "fork.knife").font(.headline)
                    Spacer()
                    if (0..<7).contains(offset) {
                        Button("一周排餐") { planningMeals = true }
                            .frame(minHeight: 44).accessibilityIdentifier("healthMealPlan")
                    }
                }.frame(minHeight: 44)
                if !intake.portions.isEmpty {
                    LabeledContent(intake.incomplete ? "已统计摄入" : "饮食摄入", value: intake.total.energy + " 大卡")
                        .monospacedDigit().padding(.vertical, 6)
                }
                ForEach(meals) { entry in
                    LabeledContent(entry.title, value: entry.amount.kcal == nil ? "—" : entry.amount.energy + " 大卡")
                        .padding(.vertical, 6)
                }
                if !intake.independentPortions.isEmpty {
                    IntakeBreakdown(intake: intake, independentOnly: true)
                }
                ForEach(plans) { meal in
                    LabeledContent("计划 · " + meal.slot.label, value: meal.dish.name)
                        .padding(.vertical, 6)
                }
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 10)
        .background(Palette.group, in: .rect(cornerRadius: 24))
    }

    private var actions: some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            Button { proposing = true } label: {
                Label("智能排期", systemImage: "sparkles")
                    .font(.headline).frame(maxWidth: .infinity, minHeight: 52)
                    .actionSurface(interactive: true)
            }
            .buttonStyle(.plain).accessibilityIdentifier("proposeWeek")
            Button(plan == nil ? "添加计划" : "编辑计划") { editing = true }
                .buttonStyle(PrimaryAction()).accessibilityIdentifier("editCalendarDay")
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
    }
}
