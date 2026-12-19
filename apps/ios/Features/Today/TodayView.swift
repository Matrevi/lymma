import SwiftUI

struct TodayView: View {
    let today: Date
    let progress: WeekProgress?
    let isCurrent: Bool

    @Environment(FrontendSession.self) private var session
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let energy = EnergyProgress(consumed: session.energy.value(on: today), goal: session.goals.calories)
        GeometryReader { geometry in
            let narrow = geometry.size.width < 380
            let inset: CGFloat = narrow ? 12 : 16
            let roomy = geometry.size.height >= 700
            let stacked = type >= .xLarge || geometry.size.width < 350
            let stageMinimum = min(geometry.size.width - inset * 2, geometry.size.height * 0.46)
            ScrollView {
                VStack(spacing: roomy ? 12 : 10) {
                    HomeHeader(today: today)
                    if session.preferences.character {
                        RoundedRectangle(cornerRadius: 32, style: .continuous)
                            .fill(Palette.group)
                            // 只让形象位吸收余量，指标按实际内容排版，大字下可整体滚动。
                            .frame(minHeight: max(0, stageMinimum), maxHeight: .infinity)
                            .overlay { MochiViewer(isCurrent: isCurrent) }
                            .clipShape(.rect(cornerRadius: 32))
                            .overlay(alignment: .topTrailing) {
                                CharacterPickerButton {
                                    Image(systemName: "arrow.left.arrow.right")
                                        .font(.body.weight(.semibold))
                                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                                        .frame(width: 44, height: 44)
                                        .actionSurface(in: Circle(), interactive: true)
                                }
                                .accessibilityLabel("切换形象")
                                .accessibilityIdentifier("changeCharacter")
                                .padding(12)
                            }
                    }
                    VStack(spacing: 0) {
                        EnergyLine(progress: energy, weather: session.preferences.weather ? .today : nil, stacked: stacked)
                            .frame(minHeight: roomy ? 66 : 62)
                        Divider()
                        DailyPlanLine(entries: session.plan(for: today, focus: progress?.focus),
                                      focus: progress?.focus, stacked: stacked)
                            .padding(.vertical, 6)
                        Divider()
                        WeekLine(progress: progress, goals: session.goals, stacked: stacked)
                            .frame(minHeight: 54)
                        Divider()
                        HydrationLine(log: session.food.hydration, plan: session.waterPlan,
                                      stacked: stacked, onHome: isCurrent)
                            .frame(minHeight: 50)
                    }
                    .padding(.horizontal, narrow ? 14 : 18)
                    .padding(.vertical, 4)
                    .background(Palette.group, in: .rect(cornerRadius: 26))
                }
                .padding(.horizontal, inset).padding(.top, 4).padding(.bottom, 12)
                .frame(minHeight: geometry.size.height, alignment: .top)
            }
            .background(Palette.homeCanvas.ignoresSafeArea())
        }
        .toolbar(.hidden, for: .navigationBar)
    }
}

private struct HomeHeader: View {
    let today: Date
    @Environment(\.dynamicTypeSize) private var type
    @ScaledMetric(relativeTo: .title) private var daySize: CGFloat = 40

    private var dateMark: some View {
        let calendar = Calendar(identifier: .gregorian)
        let day = calendar.component(.day, from: today)
        let month = calendar.component(.month, from: today)
        let weekday = today.formatted(.dateTime.weekday(.abbreviated).locale(Locale(identifier: "zh_CN")))
        return HStack(spacing: 10) {
            Text(String(day))
                .font(.system(size: daySize, weight: .black, design: .rounded).italic())
                .kerning(-1.2)
                .padding(.horizontal, 3)
                .background(alignment: .bottom) {
                    // 斜切的短线与左侧字标同向，跨日只更新数字。
                    GeometryReader { geometry in
                        let w = geometry.size.width, h = geometry.size.height
                        Path { mark in
                            mark.move(to: CGPoint(x: 0, y: h))
                            mark.addLine(to: CGPoint(x: h / 2, y: h / 4))
                            mark.addLine(to: CGPoint(x: w, y: 0))
                            mark.addLine(to: CGPoint(x: w - h / 3, y: h / 2))
                            mark.closeSubpath()
                        }
                        .fill(.linearGradient(colors: [Palette.honey, Palette.sun],
                                              startPoint: .leading, endPoint: .trailing))
                    }
                    .frame(height: daySize * 0.28)
                }
                .rollingNumber(day)
            VStack(alignment: .trailing, spacing: 1) {
                Text("\(month)月")
                Text(weekday)
            }
            .font(.subheadline.bold())
        }
        .fixedSize()
    }

    var body: some View {
        let date = TrainingDates.homeLabel(today)
        HStack(spacing: 12) {
            BrandLockup()
                .frame(width: type.isAccessibilitySize ? 124 : 156)
                .accessibilityIdentifier("homeBrand")
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            ViewThatFits(in: .horizontal) {
                if !type.isAccessibilitySize { dateMark }
                Text(date.replacingOccurrences(of: " ", with: "\n"))
                    .lineLimit(2).minimumScaleFactor(0.6)
            }
            .font(.headline)
            .multilineTextAlignment(.trailing)
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isStaticText)
            .accessibilityLabel(date)
            .accessibilityIdentifier("homeDate")
        }
        .frame(minHeight: 46)
    }
}

private struct DailyPlanLine: View {
    let entries: [PlanEntry]
    let focus: TrainingFocus?
    let stacked: Bool
    private var destination: PhoneRoute {
        if entries.count > 1 { return .todayPlan }
        return entries.first.map(PhoneRoute.preparation) ?? .cart
    }

    private var title: String {
        if entries.isEmpty { return focus.map { $0.rawValue + "训练" } ?? "自由训练" }
        let regions = Set(entries.map(\.exercise.region))
        if let region = regions.first, regions.count == 1 { return region + "训练" }
        return regions.isSubset(of: ["胸部", "肩部", "背部", "手臂"]) ? "上肢训练" : "全身训练"
    }

    var body: some View {
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) :
            AnyLayout(HStackLayout(spacing: 8))
        layout {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { direction }.fixedSize()
                VStack(alignment: .leading, spacing: 3) { direction }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            NavigationLink(value: destination) {
                HStack(spacing: 6) {
                    Image(systemName: entries.isEmpty ? "plus" : "play.fill")
                        .font(.subheadline.bold())
                    Text(entries.isEmpty ? "安排动作" : "开始训练")
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .buttonStyle(PrimaryAction(fillsWidth: stacked))
            .fixedSize(horizontal: !stacked, vertical: true)
            .accessibilityIdentifier("startWorkout")
        }
    }

    @ViewBuilder private var direction: some View {
        Text("今日计划").font(.body).foregroundStyle(Palette.muted)
        Text(title).font(.headline).accessibilityIdentifier("planDirection")
    }
}
