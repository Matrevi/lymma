import SwiftUI

struct TodayView: View {
    let today: Date
    let progress: WeekProgress?
    let start: () -> Void
    let openPlan: (PhoneRoute) -> Void

    @Environment(FrontendSession.self) private var session
    @Environment(\.dynamicTypeSize) private var type
    @State private var showEnergy = false
    @State private var showWeather = false

    var body: some View {
        let weather = session.weather(for: today)
        let energy = EnergyProgress(consumed: session.energy.value(on: today), goal: session.goals.calories)
        GeometryReader { geometry in
            let narrow = geometry.size.width < 380
            let stacked = type >= .xxLarge || geometry.size.width < 350
            let inset: CGFloat = narrow ? 12 : 16
            let roomy = geometry.size.width >= 420 && geometry.size.height >= 720
            let column: CGFloat = narrow ? 116 : roomy ? 152 : 128
            ScrollView {
                VStack(spacing: roomy ? 16 : 12) {
                    HomeHeader(start: start)
                    EnergyCard(progress: energy, column: column, stacked: stacked,
                               configure: { openPlan(.goals) }, edit: { showEnergy = true })
                    Button { showWeather = true } label: {
                        WeatherCard(weather: weather ?? LocalWeather(), column: column, stacked: stacked)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("todayWeather")
                    .accessibilityHint("调整天气和温度")
                    DailyPlanCard(entries: session.plan(for: today, focus: progress?.focus),
                                  focus: progress?.focus, stacked: stacked, roomy: roomy)
                    Button { openPlan(.week) } label: {
                        WeekCard(progress: progress, goals: session.goals, column: column, stacked: stacked)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("weeklyProgress")
                    .accessibilityHint("打开运动周计划")
                }
                .padding(.horizontal, inset).padding(.top, 8).padding(.bottom, 16)
            }
            .background(Palette.canvas.ignoresSafeArea())
        }
        .sheet(isPresented: $showEnergy) {
            EnergyEditor(day: today, reading: session.energy)
                .presentationDetents(type.isAccessibilitySize ? [.large] : [.medium, .large])
        }
        .sheet(isPresented: $showWeather) {
            WeatherEditor(day: today, weather: weather ?? LocalWeather())
                .presentationDetents(type.isAccessibilitySize ? [.large] : [.medium, .large])
        }
    }
}

private struct HomeHeader: View {
    let start: () -> Void
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let layout = type >= .xxLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) :
            AnyLayout(HStackLayout(spacing: 8))
        layout {
            Text("Lymma").font(.system(.largeTitle, weight: .black)).italic()
                .accessibilityAddTraits(.isHeader)
            if type < .xxLarge { Spacer(minLength: 0) }
            if #available(iOS 26, *), !reduceTransparency, contrast == .standard {
                controls.glassEffect(.regular, in: Capsule())
            } else {
                controls.background(Palette.group, in: Capsule())
            }
        }
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
    }

    private var controls: some View {
        HStack(spacing: 0) {
            Button(action: start) {
                Label("手动记录", systemImage: "square.and.pencil")
                    .font(.subheadline.weight(.medium))
                    .frame(minHeight: 44).padding(.leading, 16).padding(.trailing, 12)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier("startManual")
            Divider().frame(height: 20)
            NavigationLink(value: PhoneRoute.history) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.body.weight(.medium)).frame(minWidth: 48, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier("history").accessibilityLabel("训练记录")
        }
        .padding(.vertical, 2).padding(.trailing, 4)
        .buttonStyle(.plain)
    }
}

private struct WeatherCard: View {
    @Environment(\.displayScale) private var displayScale
    let weather: LocalWeather
    let column: CGFloat
    let stacked: Bool

    var body: some View {
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16)) :
            AnyLayout(HStackLayout(spacing: 16))
        layout {
            HStack(spacing: 8) {
                Image(systemName: weather.condition.symbol)
                    .symbolRenderingMode(.hierarchical)
                    .font(.system(size: column > 128 ? 44 : 36, weight: .medium))
                    .foregroundStyle(weather.condition == .sunny ? Palette.sun : .primary)
                    .accessibilityHidden(true)
                VStack(spacing: 0) {
                    Text("\(weather.temperature)°").font(.largeTitle.weight(.semibold))
                        .monospacedDigit().fixedSize()
                    Text(weather.condition.rawValue).font(.subheadline.weight(.medium))
                }
            }
            .frame(width: stacked ? nil : column)
            .overlay(alignment: .trailing) {
                if !stacked {
                    Rectangle().fill(Color(uiColor: .separator)).frame(width: 1 / displayScale)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("今日天气").font(.title2.weight(.semibold))
                    Spacer(minLength: 4)
                    CardChevron()
                }
                advice(weather.clothing, icon: "tshirt")
                advice(weather.activity, icon: "figure.run")
            }
        }
        .frame(maxWidth: .infinity, minHeight: column > 128 ? 104 : 92, alignment: .leading)
        .padding(16)
        .background(Palette.group, in: .rect(cornerRadius: 20))
    }

    private func advice(_ text: String, icon: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: icon).frame(width: 20).accessibilityHidden(true)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }.font(.subheadline)
    }
}

private struct DailyPlanCard: View {
    let entries: [PlanEntry]
    let focus: TrainingFocus?
    let stacked: Bool
    let roomy: Bool
    private var destination: PhoneRoute {
        if entries.count > 1 { return .todayPlan }
        return entries.first.map(PhoneRoute.preparation) ?? .cart
    }

    private var title: String {
        if entries.isEmpty { return focus.map { $0.rawValue + "训练" } ?? "自由训练" }
        let regions = Set(entries.map(\.exercise.region))
        if let region = regions.first, regions.count == 1 { return region + "训练" }
        return regions.contains("腿部") ? "全身训练" : "上肢训练"
    }

    var body: some View {
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16)) :
            AnyLayout(HStackLayout(spacing: 12))
        layout {
            VStack(alignment: .leading, spacing: 8) {
                Text("今日计划").font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Text(title).font(.body.weight(.medium)).accessibilityIdentifier("planDirection")
            }
            if !stacked { Spacer(minLength: 0) }
            NavigationLink(value: destination) { launchLabel }
            .buttonStyle(PrimaryAction(fillsWidth: stacked))
            .accessibilityIdentifier("startWorkout")
        }
        .frame(maxWidth: .infinity, minHeight: roomy ? 80 : 68, alignment: .leading)
        .padding(20)
        .background(Palette.group, in: .rect(cornerRadius: 20))
    }

    private var launchLabel: some View {
        Label(entries.isEmpty ? "安排动作" : "开始训练", systemImage: entries.isEmpty ? "plus" : "play.fill")
            .padding(.horizontal, 8)
    }
}

struct CardChevron: View {
    var body: some View {
        Image(systemName: "chevron.right").font(.subheadline.weight(.medium))
            .foregroundStyle(Palette.muted).accessibilityHidden(true)
    }
}
