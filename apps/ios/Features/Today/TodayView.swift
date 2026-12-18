import SwiftUI

struct TodayView: View {
    @Binding var selected: Date
    let records: [SavedSet]?
    let start: () -> Void
    @Environment(FrontendSession.self) private var session
    @Environment(\.dynamicTypeSize) private var size
    @State private var calendarOpen = false
    private var week: DateInterval { TrainingDates.week(selected) }
    private var isToday: Bool { Calendar.current.isDateInToday(selected) }

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                header
                if !size.isAccessibilitySize {
                    WeekStrip(selected: $selected, records: records ?? [])
                }
                let plan = session.plan(for: selected)
                PlanHero(entry: plan.first, isToday: isToday, count: plan.count)
                HStack {
                    Text(week.start <= Date.now && Date.now < week.end ? "本周进度" : "当周进度")
                        .font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    Spacer()
                    NavigationLink(value: PhoneRoute.history) {
                        HStack(spacing: 4) {
                            Text("查看记录")
                            Image(systemName: "chevron.right").font(.caption)
                        }.font(.subheadline.weight(.medium))
                            .frame(minHeight: 44)
                    }.accessibilityIdentifier("history")
                }
                SummaryRow(summary: records.map { TrainingSummary($0, during: week) },
                           target: session.targetDays)
                Divider()
                HStack {
                    if let last = records?.first {
                        NavigationLink(value: PhoneRoute.history) {
                            HStack {
                                Label("上次训练", systemImage: "clock.arrow.circlepath")
                                Spacer()
                                Text("徒手深蹲 · \(last.confirmedReps) 次")
                                    .foregroundStyle(Palette.muted)
                                    .accessibilityIdentifier("savedSet")
                            }
                            .font(.subheadline.weight(.medium)).frame(minHeight: 44)
                        }
                        .buttonStyle(.plain)
                    }
                    Button(action: start) {
                        HStack {
                            Image(systemName: "square.and.pencil").frame(width: 44, height: 44)
                            if records?.isEmpty != false {
                                Text("手动记录").font(.headline)
                                Spacer()
                                Image(systemName: "chevron.right").font(.footnote)
                            }
                        }.contentShape(Rectangle())
                    }
                    .accessibilityLabel("手动记录徒手深蹲")
                    .accessibilityIdentifier("startManual")
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 14)
        }
        .sheet(isPresented: $calendarOpen) {
            NavigationStack {
                DatePicker("选择训练日期", selection: $selected, displayedComponents: .date)
                    .datePickerStyle(.graphical).padding()
                    .navigationTitle("训练日历").navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("今天") { selected = .now; calendarOpen = false }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("完成") { calendarOpen = false }
                        }
                    }
            }.presentationDetents([.medium, .large])
        }
    }

    private var header: some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
        return layout {
            Text("Lymma").font(.system(.largeTitle, weight: .black)).italic()
                .tracking(-1).accessibilityAddTraits(.isHeader)
            if !size.isAccessibilitySize { Spacer() }
            Button { calendarOpen = true } label: {
                Label {
                    Text(selected, format: .dateTime.month().day().weekday(.abbreviated))
                } icon: { Image(systemName: "calendar") }
                .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
            }
            .buttonStyle(.plain).accessibilityHint("打开训练日历")
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct WeekStrip: View {
    @Binding var selected: Date
    let records: [SavedSet]

    var body: some View {
        let days = TrainingDates.days(in: TrainingDates.week(selected))
        let active = Set(records.map { Calendar.current.startOfDay(for: $0.draft.finishedAt) })
        HStack(spacing: 0) {
            ForEach(Array(days.enumerated()), id: \.offset) { offset, date in
                let current = Calendar.current.isDate(selected, inSameDayAs: date)
                Button { selected = date } label: {
                    VStack(spacing: 4) {
                        Text(["一","二","三","四","五","六","日"][offset]).font(.subheadline.weight(.medium))
                        Text(String(Calendar.current.component(.day, from: date)))
                            .font(.headline.monospacedDigit())
                            .fixedSize()
                            .foregroundStyle(current ? Color(uiColor: .systemBackground) : .primary)
                            .frame(width: 38, height: 38)
                            .background(current ? Color.primary : Color.clear, in: Circle())
                        Image(systemName: "checkmark").font(.caption2.bold())
                            .foregroundStyle(Palette.ink).frame(width: 14, height: 14)
                            .background(Palette.sun, in: Circle()).opacity(active.contains(date) ? 1 : 0)
                    }
                    .frame(maxWidth: .infinity, minHeight: 64).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(date.formatted(.dateTime.month().day().weekday()))
                .accessibilityValue(active.contains(date) ? "有训练记录" : "")
                .accessibilityAddTraits(current ? .isSelected : [])
            }
        }
    }
}

private struct PlanHero: View {
    let entry: PlanEntry?
    let isToday: Bool
    let count: Int
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let compact = typeSize >= .xxLarge
        VStack(alignment: .leading, spacing: 0) {
            if compact {
                cover.aspectRatio(1.5, contentMode: .fit)
            }
            VStack(alignment: .leading, spacing: 10) {
                Text(isToday ? "今日计划" : "当日计划").font(.headline)
                Text(entry?.exercise.title ?? "自由训练").font(.largeTitle.bold())
                    .accessibilityAddTraits(.isHeader)
                if let entry {
                    Text("\(entry.sets) 组 × \(entry.reps) 次").font(.title2.weight(.medium))
                } else {
                    Text("这天还没有安排动作").font(.subheadline)
                }
                Spacer(minLength: 24)
                NavigationLink(value: entry.map { PhoneRoute.preparation($0) } ?? .week) {
                    Label(entry == nil ? "安排计划" : isToday ? "开始训练" : "查看动作",
                          systemImage: entry == nil ? "calendar" : "play.fill")
                    .padding(.horizontal, 8)
                }
                .buttonStyle(PrimaryAction(fillsWidth: compact))
                .accessibilityIdentifier("startWorkout")
            }
            .padding(24).foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: compact ? nil : 258, alignment: .leading)
            .background {
                if !compact {
                    cover.allowsHitTesting(false)
                    LinearGradient(colors: [.black.opacity(0.9), .black.opacity(0.72), .clear],
                                   startPoint: .leading, endPoint: UnitPoint(x: 0.8, y: 0.5))
                }
            }
        }
        .background(Palette.ink)
        .clipShape(.rect(cornerRadius: 22))
        if count > 1 {
            NavigationLink("查看全部 \(count) 个动作", value: PhoneRoute.week)
        }
    }

    private var cover: some View {
        GeometryReader { proxy in
            if entry?.exercise == .squat {
                Image("lymma-squat").resizable().scaledToFill()
                    .frame(width: proxy.size.width, height: proxy.size.height, alignment: .trailing)
                    .clipped().accessibilityHidden(true)
            } else if let entry {
                ExercisePhoto(exercise: entry.exercise)
            } else {
                Image("lymma-studio").resizable().scaledToFill()
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .clipped().accessibilityHidden(true)
            }
        }
    }
}
