import SwiftUI

struct TodayView: View {
    let today: Date
    let progress: WeekProgress?
    let openPlan: (PhoneRoute) -> Void

    @Environment(FrontendSession.self) private var session
    @Environment(\.dynamicTypeSize) private var type
    @State private var showEnergy = false

    var body: some View {
        let energy = EnergyProgress(consumed: session.energy.value(on: today), goal: session.goals.calories)
        GeometryReader { geometry in
            let narrow = geometry.size.width < 380
            let stacked = type >= .xxLarge || geometry.size.width < 350
            let inset: CGFloat = narrow ? 12 : 16
            let roomy = geometry.size.width >= 420 && geometry.size.height >= 720
            let column: CGFloat = narrow ? 116 : roomy ? 152 : 128
            let gap: CGFloat = roomy ? 16 : 12
            let half = max(0, (geometry.size.width - inset * 2 - gap) / 2)
            ScrollView {
                VStack(spacing: gap) {
                    HomeHeader(today: today)
                    EnergyCard(progress: energy, column: column, stacked: stacked,
                               configure: { openPlan(.goals) }, edit: { showEnergy = true })
                    VStack(spacing: gap) {
                        if session.preferences.weather {
                            WeatherCard(weather: .today, roomy: roomy)
                        }
                        DailyPlanCard(entries: session.plan(for: today, focus: progress?.focus),
                                      focus: progress?.focus, roomy: roomy)
                    }
                    .frame(width: session.preferences.character ? half : nil)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(alignment: .trailing) {
                        if session.preferences.character {
                            RoundedRectangle(cornerRadius: 24, style: .continuous)
                                .fill(Palette.group)
                                .frame(width: half)
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                    }
                    Button { openPlan(.week) } label: {
                        WeekCard(progress: progress, goals: session.goals, column: column, stacked: stacked)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("weeklyProgress")
                    .accessibilityHint("打开运动周计划")
                }
                .padding(.horizontal, inset).padding(.top, 8).padding(.bottom, 16)
            }
            .background(Palette.homeCanvas.ignoresSafeArea())
        }
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showEnergy) {
            EnergyEditor(day: today, reading: session.energy)
                .presentationDetents(type.isAccessibilitySize ? [.large] : [.medium, .large])
        }
    }
}

private struct HomeHeader: View {
    let today: Date
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let date = TrainingDates.homeLabel(today)
        HStack(spacing: 12) {
            BrandLockup()
                .frame(width: type.isAccessibilitySize ? 124 : 156)
                .accessibilityIdentifier("homeBrand")
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            ViewThatFits(in: .horizontal) {
                Text(date).fixedSize()
                Text(date.replacingOccurrences(of: " ", with: "\n"))
                    .lineLimit(2).minimumScaleFactor(0.6)
            }
            .font(.headline)
            .multilineTextAlignment(.trailing)
            .accessibilityLabel(date)
            .accessibilityIdentifier("homeDate")
        }
        .frame(minHeight: 56)
    }
}

private struct WeatherCard: View {
    let weather: LocalWeather
    let roomy: Bool

    var body: some View {
        HStack(spacing: roomy ? 16 : 12) {
            Image(systemName: weather.condition.symbol)
                .resizable().scaledToFit()
                .frame(width: roomy ? 56 : 46, height: roomy ? 56 : 46)
                .foregroundStyle(weather.condition == .sunny ? Palette.sun : .primary)
            VStack(spacing: 2) {
                Text(weather.degrees).font(.largeTitle.weight(.semibold)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.6)
                Text(weather.condition.rawValue).font(.body.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: roomy ? 108 : 92)
        .padding(.vertical, 10)
        .background(Palette.group, in: .rect(cornerRadius: 24))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(weather.spokenValue)
        .accessibilityIdentifier("todayWeather")
    }
}

private struct DailyPlanCard: View {
    let entries: [PlanEntry]
    let focus: TrainingFocus?
    let roomy: Bool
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
        VStack(alignment: .leading, spacing: roomy ? 12 : 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text("今日计划").font(.body.weight(.medium)).accessibilityAddTraits(.isHeader)
                Text(title).font(.title3.weight(.semibold)).accessibilityIdentifier("planDirection")
            }
            .fixedSize(horizontal: false, vertical: true)
            NavigationLink(value: destination) {
                let label = entries.isEmpty ? "安排动作" : "开始训练"
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        Image(systemName: entries.isEmpty ? "plus" : "play.fill")
                        Text(label)
                    }.fixedSize()
                    Text(label).multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .buttonStyle(PrimaryAction())
            .accessibilityIdentifier("startWorkout")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(roomy ? 16 : 12)
        .background(Palette.group, in: .rect(cornerRadius: 24))
    }
}

struct CardChevron: View {
    var body: some View {
        Image(systemName: "chevron.right").font(.headline)
            .frame(width: 44, height: 44)
            .actionSurface(in: Circle(), interactive: true)
            .accessibilityHidden(true)
    }
}
