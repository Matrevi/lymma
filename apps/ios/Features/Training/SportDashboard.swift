import SwiftUI

struct SportDashboard: View {
    let today: Date
    let records: [SavedSet]?
    let focus: TrainingFocus?
    let start: (Exercise) -> Void
    var watchCard: WatchLinkSummaryCard? = nil

    @Environment(FrontendSession.self) private var session
    @Environment(\.dynamicTypeSize) private var size
    @State private var editing = false

    private var plan: DayPlan? { session.dayPlan(today, today: today, focus: focus) }
    private var week: [Date] { SportDates.week(today) }

    var body: some View {
        GeometryReader { geometry in
            content(width: geometry.size.width, compact: geometry.size.width < 410 || geometry.size.height < 748)
        }
        .background(Palette.homeCanvas.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $editing) { DayPlanEditor(date: today, original: plan) }
    }

    private func content(width: CGFloat, compact: Bool) -> some View {
        ScrollView {
            VStack(spacing: compact ? 10 : 14) {
                header
                VStack(spacing: compact ? 8 : 12) {
                    if size >= .xxLarge {
                        ScrollView(.horizontal) {
                            strip.frame(minWidth: max(0, width - 42))
                        }.scrollIndicators(.hidden)
                    } else { strip }
                    Divider().padding(.horizontal, 8)
                    todayPlan.padding(.horizontal, 7)
                }
                .padding(.horizontal, 7).padding(.vertical, compact ? 10 : 14)
                .background(Palette.group, in: .rect(cornerRadius: 24))
                shortcuts
                watchCard
                SportTrends(today: today, records: records, compact: compact).padding(.top, compact ? 2 : 6)
            }
            .padding(.horizontal, 14).padding(.top, compact ? 4 : 8).padding(.bottom, 24)
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            NavigationLink(value: PhoneRoute.sportCalendar(today)) {
                HStack(spacing: 8) {
                    Text("\(SportDates.calendar.component(.month, from: today))月")
                        .font(.system(.largeTitle, design: .rounded, weight: .bold))
                    Image(systemName: "chevron.down").font(.subheadline.bold())
                }.frame(minHeight: 48)
            }
            .accessibilityLabel("训练日历").accessibilityIdentifier("sportMonth")
            Spacer(minLength: 0)
            HStack(spacing: 0) {
                NavigationLink(value: PhoneRoute.week) {
                    HStack(spacing: 7) {
                        Image(systemName: "calendar")
                        if size < .xxLarge { Text("周计划").fixedSize() }
                    }
                    .padding(.horizontal, 14).frame(minWidth: 48, minHeight: 46)
                }.accessibilityLabel("周计划")
                Divider().frame(height: 20)
                NavigationLink(value: PhoneRoute.cart) {
                    Image(systemName: "bag")
                        .frame(width: 50, height: 46)
                        .overlay(alignment: .topTrailing) {
                            if !session.cart.entries.isEmpty {
                                Text("\(session.cart.entries.count)")
                                    .font(.caption2.bold()).monospacedDigit()
                                    .frame(minWidth: 18, minHeight: 18)
                                    .foregroundStyle(Palette.ink).background(Palette.sun, in: Capsule())
                                    .padding(2)
                            }
                        }
                }
                .accessibilityLabel("训练计划车")
                .accessibilityValue("\(session.cart.entries.count) 个动作")
                .accessibilityIdentifier("sportCart")
            }
            .font(.headline).dynamicTypeSize(...DynamicTypeSize.xxxLarge).actionSurface()
        }.buttonStyle(.plain).padding(.horizontal, 4)
    }

    private var strip: some View {
        let calendar = SportDates.calendar
        let training = SportHistory.confirmedDays(records, today: today, calendar: calendar)
        return HStack(spacing: 0) {
            ForEach(Array(week.enumerated()), id: \.element) { index, day in
                let isToday = calendar.isDate(day, inSameDayAs: today)
                let plan = session.dayPlan(day, today: today, focus: focus)
                let trained = training.contains(day)
                NavigationLink(value: PhoneRoute.sportCalendar(day)) {
                    VStack(spacing: 5) {
                        Text(SportDates.weekdays[index]).font(.subheadline.weight(.medium))
                            .foregroundStyle(Palette.muted)
                        VStack(spacing: 5) {
                            Text("\(calendar.component(.day, from: day))")
                                .font(.system(.title3, design: .rounded, weight: .bold))
                            Text(plan?.shortTitle ?? "—")
                                .font(.subheadline.weight(isToday ? .bold : .medium))
                                .foregroundStyle(isToday ? Palette.ink : (plan?.isRest == true ? Palette.muted : Color.primary))
                        }
                        .foregroundStyle(isToday ? Palette.ink : Color.primary)
                        .padding(.vertical, 7)
                        .frame(minWidth: 44, maxWidth: .infinity)
                        .background(isToday ? Palette.sun : .clear, in: .rect(cornerRadius: 14))
                        .overlay(alignment: .topTrailing) {
                            if trained {
                                Image(systemName: "checkmark.circle.fill").font(.caption2)
                                    .foregroundStyle(isToday ? Palette.ink : Palette.success)
                            }
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(TrainingDates.homeLabel(day) + "，" + (plan?.displayTitle ?? "未安排")
                                    + (trained ? "，有训练记录" : ""))
                .accessibilityAddTraits(isToday ? .isSelected : [])
                .accessibilityIdentifier("sportWeek.\(index)")
            }
        }
    }

    private var todayPlan: some View {
        let stacked = size >= .xxLarge
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            Button { editing = true } label: {
                HStack(spacing: 8) {
                    Text(plan?.displayTitle ?? "今日计划").font(.title2.bold())
                        .multilineTextAlignment(.leading).lineLimit(stacked ? nil : 2)
                    Image(systemName: "pencil").font(.body.weight(.medium))
                }
                .frame(minHeight: 44)
            }
            .buttonStyle(.plain).accessibilityIdentifier("editSportToday")
            .accessibilityHint("编辑今日计划")
            if !stacked { Spacer(minLength: 0) }
            if let plan, !plan.entries.isEmpty {
                NavigationLink(value: plan.startRoute) {
                    Label("开始训练", systemImage: "play.fill")
                        .frame(minWidth: stacked ? nil : 96)
                }
                .buttonStyle(PrimaryAction(fillsWidth: stacked))
                .fixedSize(horizontal: !stacked, vertical: true)
                .accessibilityIdentifier("startSportToday")
            } else {
                NavigationLink(value: PhoneRoute.library) {
                    Label("选动作", systemImage: "plus")
                        .frame(minWidth: stacked ? nil : 96)
                }.buttonStyle(PrimaryAction(fillsWidth: stacked))
                .fixedSize(horizontal: !stacked, vertical: true)
            }
        }
    }

    private var shortcuts: some View {
        let stacked = size.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        return layout {
            NavigationLink(value: PhoneRoute.library) {
                shortcut("动作库", symbol: "square.3.layers.3d")
            }.accessibilityIdentifier("openLibrary")
            separator
            Menu {
                ForEach(Exercise.allCases) { exercise in
                    NavigationLink(exercise.title, value: PhoneRoute.preparation(PlanEntry(exercise: exercise)))
                }
            } label: { shortcut("相机计次", symbol: "viewfinder") }
            .accessibilityIdentifier("chooseCamera")
            Menu {
                ForEach(Exercise.allCases) { exercise in
                    Button(exercise.title) { start(exercise) }
                        .accessibilityIdentifier(exercise.journalID == nil ? "manual." + exercise.id : "manual.journal")
                }
            } label: { shortcut("手动记录", symbol: "square.and.pencil") }
            .accessibilityIdentifier("startManual")
        }
        .buttonStyle(.plain)
        .actionSurface(in: .rect(cornerRadius: 24))
    }

    @ViewBuilder private var separator: some View {
        if size.isAccessibilitySize { Divider().padding(.horizontal, 20) }
        else { Divider().frame(height: 28) }
    }

    private func shortcut(_ title: String, symbol: String) -> some View {
        let layout = size.isAccessibilitySize ? AnyLayout(HStackLayout()) : AnyLayout(VStackLayout(spacing: 6))
        return layout {
            Image(systemName: symbol).font(.title3.weight(.medium))
            Text(title).font(.subheadline.weight(.semibold))
        }
        .frame(maxWidth: .infinity, minHeight: 64).contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
