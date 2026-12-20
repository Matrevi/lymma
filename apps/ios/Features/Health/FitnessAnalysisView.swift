import SwiftUI
import TrainingCore

enum FitnessFocus: Hashable {
    case overview, metrics, region(AvatarMuscleZone), movement(String), guide(String)
}

/// 当日动作和近 7 天来源分开解析。查看教学时始终不传入个人组或相机评价。
struct FitnessSelection {
    struct Source: Identifiable {
        let date: Date
        let title: String
        let sets: Int
        let equipment: String?
        let focus: FitnessFocus
        var route: PhoneRoute { .fitnessAnalysis(date, focus: focus) }
        var id: PhoneRoute { route }
    }

    let zone: FitnessReport.MuscleProgress.Zone?
    let movement: FitnessReport.Movement?
    let rule: FitnessGuide?
    var importedSource: FitnessReport.MuscleProgress.ImportedMovement? {
        guard movement == nil, let rule else { return nil }
        return zone?.importedMovements.first { $0.id == rule.id }
    }
    let guides: [ExerciseDefinition]
    var showsFormReview: Bool {
        demo != nil || movement?.reviews.contains(where: { $0.evaluated > 0 }) == true
    }

    var demo: Exercise? {
        guard let rule else { return nil }
        return Exercise.allCases.first { $0.cameraExerciseID == rule.id }
    }

    init(report: FitnessReport, focus: FitnessFocus) {
        let progress = report.muscleProgress
        let today = report.movements
        let id: AvatarMuscleZone?
        let requestedGuide: FitnessGuide?
        switch focus {
        case .movement(let key):
            movement = today.first { $0.id == key }
            id = movement?.zone
            requestedGuide = nil
        case .region(let region):
            id = region
            movement = today.first { $0.zone == region }
            requestedGuide = nil
        case .guide(let key):
            requestedGuide = FitnessGuide.lookup(key)
            id = requestedGuide?.primaryZone
            movement = nil
        case .overview, .metrics:
            movement = today.first
            requestedGuide = nil
            if let movement {
                id = movement.zone
            } else if report.hasTraining || progress.source == .unavailable {
                // 仅手表场次没有关联动作，不能自动套用一个力量动作。
                id = nil
            } else {
                id = progress.zones.first { ($0.count ?? 0) > 0 }?.id ?? .legs
            }
        }
        zone = progress.zones.first { $0.id == id }
        guides = ExerciseCatalog.all.filter { $0.primaryZone == id }
        if let movement {
            rule = FitnessGuide.lookup(movement.id)
        } else {
            let firstID = zone?.importedMovements.first?.id
            let fallbackID = firstID ?? guides.first?.id
            rule = requestedGuide ?? fallbackID.flatMap(FitnessGuide.lookup)
        }
    }

    var sources: [Source] {
        let calendar = SportDates.calendar
        var result = [Source]()
        for movement in zone?.movements ?? [] {
            let days: [Date: [SavedSet]] = Dictionary(grouping: movement.sets) { set in
                calendar.startOfDay(for: set.draft.finishedAt)
            }
            for (day, groups) in days {
                result.append(Source(date: day, title: movement.title, sets: groups.count,
                                     equipment: FitnessGuide.lookup(movement.id)?.equipmentName, focus: .movement(movement.id)))
            }
        }
        return result.sorted { lhs, rhs in
            if lhs.date == rhs.date { return lhs.title < rhs.title }
            return lhs.date > rhs.date
        }
    }
}

struct FitnessAnalysisView: View {
    let report: FitnessReport
    let journalAvailable: Bool
    var focus: FitnessFocus = .overview
    var onSelection: ((AvatarMuscleZone) -> Void)?
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selection: FitnessFocus?
    @State private var positioned = false
    @State private var libraryOpen = false
    @State private var libraryChoice: String?
    private enum SectionID { case regions, action, metrics }

    var body: some View {
        let current = FitnessSelection(report: report, focus: selection ?? focus)
        let outdoor = report.runningOnly
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    summary
                    if outdoor {
                        section(1, "户外运动信息") { FitnessMetrics(report: report) }.id(SectionID.metrics)
                    }
                    section(outdoor ? 2 : 1, "部位与动作") {
                        VStack(alignment: .leading, spacing: 12) {
                            RegionPicker(progress: report.muscleProgress, selected: current.zone?.id) {
                                selection = .region($0)
                            }
                            regionSources(current, proxy: proxy)
                            Button { libraryOpen = true } label: {
                                Label("查看动作库", systemImage: "books.vertical")
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .accessibilityIdentifier("analysisLibrary")
                        }
                    }
                    .id(SectionID.regions)
                    if current.zone != nil || current.movement != nil || !outdoor {
                        section(outdoor ? 3 : 2, "动作详情") {
                            demonstration(current, proxy: proxy)
                        }
                        .id(SectionID.action)
                        if current.showsFormReview {
                            section(outdoor ? 4 : 3, "姿势纠正") {
                                FormReviewView(movement: current.movement, demo: current.demo)
                            }
                        }
                    }
                    if !outdoor {
                        section(current.showsFormReview ? 4 : 3, "健身基础信息") {
                            FitnessMetrics(report: report)
                        }
                        .id(SectionID.metrics)
                    }
                }
                .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 28)
            }
            .sheet(isPresented: $libraryOpen, onDismiss: {
                guard let id = libraryChoice else { return }
                libraryChoice = nil
                selection = report.movements.contains { $0.id == id } ? .movement(id) : .guide(id)
                scroll(to: .action, proxy: proxy)
            }) {
                FitnessExerciseLibrary(region: current.zone?.id) { libraryChoice = $0 }
            }
            .task {
                guard !positioned else { return }
                positioned = true
                switch focus {
                case .metrics: proxy.scrollTo(SectionID.metrics, anchor: .top)
                case .movement, .guide: proxy.scrollTo(SectionID.action, anchor: .top)
                case .region where outdoor: proxy.scrollTo(SectionID.regions, anchor: .top)
                default: break
                }
            }
        }
        .onChange(of: current.zone?.id, initial: true) { _, zone in
            if let zone { onSelection?(zone) }
        }
        .background(Palette.homeCanvas.ignoresSafeArea())
        .navigationTitle(outdoor ? "户外运动分析" : "健身数据分析")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var summary: some View {
        VStack(spacing: 6) {
            Text(TrainingDates.homeLabel(report.date))
                .font(.subheadline.weight(.medium))
            if !journalAvailable { Text("训练日记暂不可用") }
            if journalAvailable && !report.hasTraining && report.muscleProgress.source != .reference {
                Text("当天暂无训练记录")
            } else if let first = report.sets.first, let last = report.sets.last {
                let time = first.draft.finishedAt.formatted(date: .omitted, time: .shortened)
                let end = last.draft.finishedAt.formatted(date: .omitted, time: .shortened)
                Text("\(time == end ? time : time + " – " + end) · \(report.sets.count) 组，共 \(report.reps) 次")
            } else if !report.watches.isEmpty {
                Text("来自 Apple Watch · \(report.watches.count) 场训练")
            }
        }
        .font(.footnote).foregroundStyle(Palette.muted)
        .frame(maxWidth: .infinity).multilineTextAlignment(.center)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(journalAvailable && !report.hasTraining ? "analysisEmpty" : "analysisSummary")
    }

    private func section<Content: View>(_ number: Int, _ title: String,
                                        @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 9) {
                Text(String(format: "%02d", number))
                    .font(.system(.footnote, design: .rounded, weight: .bold))
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .foregroundStyle(Palette.ink).background(Palette.honey, in: Capsule())
                    .accessibilityHidden(true)
                Text(title).font(.title3.bold()).accessibilityAddTraits(.isHeader)
            }
            .padding(.leading, 3)
            content().frame(maxWidth: .infinity, alignment: .leading).healthGroup()
        }
    }

    @ViewBuilder private func regionSources(_ current: FitnessSelection, proxy: ScrollViewProxy) -> some View {
        if let zone = current.zone {
            Divider()
            HStack {
                Text(zone.title + "动作").font(.headline)
                Spacer(minLength: 5)
                if let level = zone.level, let percent = zone.percent {
                    let total = zone.count.map { "\($0) 组 · " } ?? ""
                    Text("\(total)\(level.title) \(percent)%").font(.subheadline).foregroundStyle(Palette.muted)
                }
            }
            if !zone.importedMovements.isEmpty {
                VStack(spacing: 0) {
                    ForEach(zone.importedMovements) { item in
                        Button {
                            selection = .guide(item.id)
                            scroll(to: .action, proxy: proxy)
                        } label: {
                            sourceLabel(item.title, equipment: FitnessGuide.lookup(item.id)?.equipmentName,
                                        value: "\(SportDates.dateLabel(item.date)) · \(item.count) 组")
                        }
                        .accessibilityIdentifier("analysisSource." + item.id)
                    }
                }.buttonStyle(.plain)
            } else if current.sources.isEmpty {
                if report.muscleProgress.source == .recorded {
                    Text("近 7 天没有已确认的\(zone.title)动作。").font(.subheadline).foregroundStyle(Palette.muted)
                }
                if let rule = current.rule {
                    Button {
                        scroll(to: .action, proxy: proxy)
                    } label: {
                        sourceLabel(rule.displayName, equipment: rule.equipmentName, value: "动作要点")
                    }.buttonStyle(.plain)
                }
            } else {
                VStack(spacing: 0) {
                    ForEach(current.sources) { item in
                        let sameDay = SportDates.calendar.isDate(item.date, inSameDayAs: report.date)
                        let value = "\(SportDates.dateLabel(item.date)) · \(item.sets) 组"
                        if sameDay {
                            Button {
                                selection = item.focus
                                scroll(to: .action, proxy: proxy)
                            } label: { sourceLabel(item.title, equipment: item.equipment, value: value) }
                        } else {
                            NavigationLink(value: item.route) { sourceLabel(item.title, equipment: item.equipment, value: value) }
                        }
                    }
                }.buttonStyle(.plain)
            }
        } else if current.movement != nil {
            Text("这个动作尚未归类。").foregroundStyle(Palette.muted)
        } else {
            Text("选择部位，查看对应动作。").foregroundStyle(Palette.muted)
        }
    }

    private func scroll(to id: SectionID, proxy: ScrollViewProxy) {
        withAnimation(reduceMotion ? nil : .snappy) { proxy.scrollTo(id, anchor: .top) }
    }

    private func sourceLabel(_ title: String, equipment: String?, value: String) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).fontWeight(.medium)
                Text([equipment, value].compactMap { $0 }.joined(separator: " · "))
                    .font(.footnote).foregroundStyle(Palette.muted)
            }.padding(.vertical, 5)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.muted)
        }
        .font(.subheadline).frame(minHeight: 44).contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func demonstration(_ current: FitnessSelection, proxy: ScrollViewProxy) -> some View {
        let title = current.movement?.title ?? current.rule?.displayName ?? "当天暂无动作记录"
        let movements = report.movements
        VStack(alignment: .leading, spacing: 12) {
            let layout = size >= .xxLarge ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
            layout {
                if movements.count + current.guides.count > 1 || (current.rule == nil && !movements.isEmpty) {
                    Menu {
                        if !movements.isEmpty {
                            Section("当天已确认") {
                                ForEach(movements) { movement in
                                    Button("\(movement.title) · \(movement.sets.count) 组") { selection = .movement(movement.id) }
                                }
                            }
                        }
                        if let zone = current.zone, !current.guides.isEmpty {
                            Section(zone.title + "动作") {
                                ForEach(current.guides, id: \.id) { rule in
                                    Button(rule.displayName) {
                                        selection = movements.contains { $0.id == rule.id } ? .movement(rule.id) : .guide(rule.id)
                                    }
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Text(title)
                            Image(systemName: "chevron.down").font(.caption.bold())
                        }.frame(minHeight: 44)
                    }.accessibilityIdentifier("analysisMovements")
                } else {
                    Text(title)
                }
                if size < .xxLarge { Spacer(minLength: 0) }
                if let zone = current.zone {
                    Button {
                        scroll(to: .regions, proxy: proxy)
                    } label: {
                        Label(zone.title, systemImage: "figure.stand").frame(minHeight: 44)
                    }
                    .accessibilityHint("查看对应部位的训练度")
                    .accessibilityIdentifier("analysisMovementRegion")
                }
            }.font(.headline)
            if let guide = current.rule {
                Label(guide.equipmentName, systemImage: guide.equipment == .bodyOnly ? "figure.stand" : "dumbbell")
                    .font(.subheadline).foregroundStyle(Palette.muted)
            }
            if let movement = current.movement {
                DisclosureGroup("\(SportDates.dateLabel(report.date)) · 已确认 \(movement.sets.count) 组 · \(movement.reps) 次") {
                    ForEach(movement.sets, id: \.draft.setID) { saved in
                        HStack {
                            Text(saved.draft.finishedAt, style: .time)
                            Spacer()
                            Text("\(saved.confirmedReps) 次")
                        }.monospacedDigit().padding(.vertical, 4)
                    }
                }.font(.subheadline).id(movement.id)
            } else if let source = current.importedSource {
                Text("\(SportDates.dateLabel(source.date)) · \(source.count) 组")
                    .font(.subheadline).monospacedDigit()
            }
            if let rule = current.rule {
                guideContent(rule, demo: current.demo)
            } else {
                Text(current.movement == nil ? "请选择训练部位查看动作要点。" : "这个动作暂无标准示范。")
                    .font(.subheadline).foregroundStyle(Palette.muted)
            }
        }
    }

    @ViewBuilder private func guideContent(_ guide: FitnessGuide, demo: Exercise?) -> some View {
        if let demo {
            ExercisePlayer(exercise: demo).id(demo)
        } else if ExercisePoseGuide.supports(guide.id) {
            ExercisePoseGuide(exerciseID: guide.id)
        } else {
            MuscleDiagram(back: guide.primaryZone == .back, zones: [], selected: guide.primaryZone) { _ in }
                .frame(height: 190).allowsHitTesting(false)
                .accessibilityLabel("主练" + guide.regionName)
        }
        if !guide.cues.isEmpty {
            Text("动作要领").font(.headline)
            ForEach(Array(guide.cues.enumerated()), id: \.offset) { index, cue in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("\(index + 1)").fontWeight(.semibold).monospacedDigit().foregroundStyle(Palette.muted)
                    Text(cue).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
        } else {
            Text("这个动作暂无分步说明。").foregroundStyle(Palette.muted)
        }
        if !guide.commonMistakes.isEmpty {
            Divider()
            Text("常见错误").font(.headline)
            Text(guide.commonMistakes.joined(separator: "、") + "。")
                .font(.subheadline).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct FormReviewView: View {
    let movement: FitnessReport.Movement?
    let demo: Exercise?

    @ViewBuilder private var diagram: some View {
        if let demo, let guide = ExerciseMedia(exercise: demo).guide {
            let joint = demo == .squat ? "膝部" : demo == .raise ? "肩部" : "肘部"
            Image(uiImage: guide).resizable().scaledToFit().clipShape(.rect(cornerRadius: 16))
                .accessibilityLabel(demo.title + "关节示意，橙色标出" + joint)
        }
    }

    var body: some View {
        let reviews = movement?.reviews ?? []
        let count = reviews.reduce(0) { $0 + $1.evaluated }
        let clean = reviews.reduce(0) { $0 + $1.clean }
        let cues = Set(reviews.flatMap(\.cueIDs))
        VStack(alignment: .leading, spacing: 12) {
            if count > 0 {
                HStack {
                    Text(movement?.title ?? "动作反馈").font(.headline)
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("无提示占比").font(.caption).foregroundStyle(Palette.muted)
                        Text(Double(clean) / Double(count), format: .percent.precision(.fractionLength(0)))
                            .font(.title2.bold()).monospacedDigit().foregroundStyle(.tint)
                    }
                }
                diagram
                Label("相机评估 \(count) 次，\(clean) 次未触发纠姿提示", systemImage: "checkmark.circle")
                    .accessibilityIdentifier("analysisEvaluation")
                let up = reviews.reduce(0.0) { $0 + $1.concentricSeconds } / Double(count)
                let down = reviews.reduce(0.0) { $0 + $1.eccentricSeconds } / Double(count)
                if up > 0 && down > 0 {
                    Text("平均向心 \(up, specifier: "%.1f") 秒 · 离心 \(down, specifier: "%.1f") 秒")
                        .monospacedDigit().foregroundStyle(Palette.muted)
                }
                ForEach(CoachingCueID.allCases.filter { cues.contains($0.rawValue) }, id: \.self) { cue in
                    Label(cue.spokenText, systemImage: "exclamationmark.triangle")
                        .labelStyle(FormCueLabel())
                }
                Text(demo == nil ? "只统计相机可评价的次数。" : "只统计相机可评价的次数。图中橙点标出示范关节。")
                    .font(.footnote).foregroundStyle(Palette.muted)
            } else {
                if demo != nil {
                    Label("标准关节示意", systemImage: "figure.mind.and.body").font(.headline)
                    diagram
                }
                Text(movement == nil ? "图中橙点标出动作时可留意的关节。" : "暂无姿势记录。使用前置相机完成动作并确认保存后，这里会显示可用的动作节奏和纠姿提示。")
                    .foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.subheadline)
    }

    private struct FormCueLabel: LabelStyle {
        func makeBody(configuration: Configuration) -> some View {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                configuration.icon.foregroundStyle(.tint)
                configuration.title
            }
        }
    }
}

private struct FitnessMetrics: View {
    let report: FitnessReport
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.colorScheme) private var scheme
    @ScaledMetric(relativeTo: .body) private var cell: CGFloat = 112

    private var duration: String? {
        guard let seconds = report.duration.flatMap({ Int(exactly: $0.rounded()) }) else { return nil }
        return Duration.seconds(seconds).formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }

    private var footnote: String {
        let counts = report.watchEstimate != nil
            ? "手表估计的组次未经确认，不计入正式汇总或奖励。"
            : ""
        let time = report.includesLegacyDuration
            ? "旧记录按起止时间计算，可能包含暂停。"
            : (report.watches.isEmpty ? "" : "手表时长不含暂停。")
        let route = report.hasRoute ? "步数和距离只统计跑步与步行。" : ""
        return counts + time + route + "横线表示暂无读数。"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: size.isAccessibilitySize ? 190 : cell), spacing: 8)], spacing: 8) {
                metric("总时长", duration)
                if !report.runningOnly {
                    let automatic = report.watchEstimate
                    if !report.sets.isEmpty || automatic == nil {
                        metric(automatic == nil ? "组 / 次" : "组 / 次（确认）",
                               report.sets.isEmpty ? nil : "\(report.sets.count) / \(report.reps)",
                               tint: scheme == .dark ? Palette.sun : Palette.amber)
                    }
                    if let estimate = automatic {
                        metric("手表估计", estimate, tint: scheme == .dark ? Palette.sun : Palette.amber,
                               stacked: estimate.replacingOccurrences(of: " · ", with: "\n"))
                    }
                }
                metric("平均心率", report.heartRate.map(String.init), unit: "次/分", tint: Color(uiColor: .systemRed))
                if report.hasRoute {
                    metric("步数", report.steps.map(String.init), tint: Color(uiColor: .systemBlue))
                    let distance = report.distanceReading
                    metric("距离", distance?.value, unit: distance?.unit ?? "", tint: Palette.success)
                }
            }
            Text(footnote)
                .font(.footnote).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
            if !report.watches.isEmpty {
                ForEach(report.watches) { workout in
                    Divider()
                    let layout = size.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                        : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
                    layout {
                        Label {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(workout.meta.activityName)
                                if let value = report.watchEstimate(for: workout) {
                                    Text("手表估计 \(value)")
                                        .font(.footnote).foregroundStyle(Palette.muted).monospacedDigit()
                                }
                            }
                        } icon: {
                            Image(systemName: workout.meta.resolvedKind == .route ? "figure.run" : "dumbbell")
                        }
                        if !size.isAccessibilitySize { Spacer(minLength: 4) }
                        Text("\(workout.meta.startDate, style: .time) 开始").monospacedDigit().layoutPriority(1)
                    }
                    .font(.subheadline)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func metric(_ title: String, _ value: String?, unit: String = "", tint: Color = .primary,
                        stacked: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.caption).foregroundStyle(Palette.muted)
            Group {
                if let stacked, let value {
                    ViewThatFits(in: .horizontal) {
                        Text(value).font(.title3.bold()).fixedSize()
                        Text(value).font(.headline.bold()).fixedSize()
                        Text(stacked).font(.headline.bold()).fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    Text(value ?? "—").font(.title3.bold())
                    + Text(value == nil || unit.isEmpty ? "" : " " + unit).font(.caption2)
                }
            }
                .monospacedDigit().foregroundStyle(value == nil ? Palette.muted : tint)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(Palette.homeCanvas, in: .rect(cornerRadius: 13))
        .accessibilityElement(children: .ignore).accessibilityLabel(title)
        .accessibilityValue(value.map { $0 + unit } ?? "暂无读数")
    }
}
