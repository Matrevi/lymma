import SwiftUI
import TrainingCore

struct FitnessAnalysisView: View {
    let report: FitnessReport
    let journalAvailable: Bool
    @Environment(\.dynamicTypeSize) private var size
    @State private var movementID: String?

    var body: some View {
        let movements = report.movements
        let current = movements.first { $0.id == movementID } ?? movements.first
        // 空白日的示范和关节图共用同一教学动作，不写入当天记录。
        let demo: Exercise? = report.hasTraining ? current?.demo : .squat
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                summary
                if !report.runningOnly {
                    section(1, "标准动作演示") {
                        demonstration(current, movements: movements, demo: demo)
                    }
                    section(2, "姿势纠正") {
                        FormReviewView(movement: current, demo: demo)
                    }
                }
                section(report.runningOnly ? 1 : 3, "健身基础信息") {
                    FitnessMetrics(report: report)
                }
                if !report.runningOnly {
                    section(4, "训练部位") {
                        TrainingRegions(regions: report.regions)
                    }
                }
            }
            .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 28)
        }
        .background(Palette.homeCanvas.ignoresSafeArea())
        .navigationTitle(report.runningOnly ? "户外运动分析" : "健身数据分析")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var summary: some View {
        VStack(spacing: 6) {
            Text(TrainingDates.homeLabel(report.date))
                .font(.subheadline.weight(.medium))
            if !journalAvailable {
                Text("训练日记暂不可用")
            } else if !report.hasTraining {
                Text("当天暂无训练记录")
            } else if let first = report.sets.first, let last = report.sets.last {
                let time = first.draft.finishedAt.formatted(date: .omitted, time: .shortened)
                let end = last.draft.finishedAt.formatted(date: .omitted, time: .shortened)
                Text("\(time == end ? time : time + " – " + end) · \(report.sets.count) 组，共 \(report.reps) 次")
            } else {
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

    @ViewBuilder private func demonstration(_ current: FitnessReport.Movement?,
                                             movements: [FitnessReport.Movement], demo: Exercise?) -> some View {
        let rule = current?.definition ?? (report.hasTraining ? nil : ExerciseCatalog.definition(for: ExerciseCatalog.bodyweightSquatID))
        VStack(alignment: .leading, spacing: 12) {
            let layout = size >= .xxLarge ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
            layout {
                if movements.count > 1, let current {
                    Menu {
                        Picker("当天动作", selection: Binding(get: { current.id }, set: { movementID = $0 })) {
                            ForEach(movements) { movement in
                                Text("\(movement.title) · \(movement.sets.count) 组").tag(movement.id)
                            }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Text(current.title)
                            Image(systemName: "chevron.down").font(.caption.bold())
                        }
                        .frame(minHeight: 44)
                    }.accessibilityIdentifier("analysisMovements")
                } else {
                    Text(current?.title ?? (report.hasTraining ? "暂无已确认动作" : "徒手深蹲"))
                }
                if size < .xxLarge { Spacer(minLength: 0) }
                if demo != nil {
                    Label(report.hasTraining ? "标准示范" : "动作参考", systemImage: "figure.strengthtraining.traditional")
                        .font(.footnote.weight(.medium)).foregroundStyle(Palette.muted)
                }
            }.font(.headline)
            if let demo {
                ExercisePlayer(exercise: demo).id(demo)
            }
            if let rule {
                Text(rule.cues.joined(separator: "，") + "。")
                    .font(.subheadline).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
            } else {
                Text("本次未记录可演示的动作。").font(.subheadline).foregroundStyle(Palette.muted)
            }
            if let current {
                Text("已确认 \(current.sets.count) 组 · \(current.reps) 次")
                    .font(.footnote).foregroundStyle(Palette.muted)
            }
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
                Text("只统计相机可评价的次数。图中橙点标出示范关节。")
                    .font(.footnote).foregroundStyle(Palette.muted)
            } else {
                if demo != nil {
                    Label("标准关节示意", systemImage: "figure.mind.and.body").font(.headline)
                    diagram
                }
                Text("暂无姿势记录。使用前置相机完成动作并确认保存后，这里会显示可用的动作节奏和纠姿提示。")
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
    @ScaledMetric(relativeTo: .body) private var cell: CGFloat = 96

    private var duration: String? {
        guard let seconds = report.duration.flatMap({ Int(exactly: $0.rounded()) }) else { return nil }
        return Duration.seconds(seconds).formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }

    private var footnote: String {
        if report.runningOnly { return "指标来自手表。横线表示暂无读数。" }
        let counts = report.sets.isEmpty && report.watchCount != nil
            ? "组次为手表自动计数，未经确认，不计入汇总。"
            : "组次取自已确认的日记。"
        return counts + "时长不含暂停，步数和距离只统计跑步与步行。横线表示暂无读数。"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: size.isAccessibilitySize ? 190 : cell), spacing: 8)], spacing: 8) {
                metric("总时长", duration)
                if !report.runningOnly {
                    if report.sets.isEmpty, let watch = report.watchCount {
                        metric("组 / 次（手表）", "\(watch.sets.map(String.init) ?? "—") / \(watch.reps)",
                               tint: scheme == .dark ? Palette.sun : Palette.amber)
                    } else {
                        metric("组 / 次", report.sets.isEmpty ? nil : "\(report.sets.count) / \(report.reps)",
                               tint: scheme == .dark ? Palette.sun : Palette.amber)
                    }
                }
                metric("平均心率", report.heartRate.map(String.init), unit: "次/分", tint: Color(uiColor: .systemRed))
                metric("步数", report.steps.map(String.init), tint: Color(uiColor: .systemBlue))
                metric("距离", report.meters.map { ($0 / 1000).formatted(.number.precision(.fractionLength(2))) },
                       unit: "公里", tint: Palette.success)
            }
            Text(footnote)
                .font(.footnote).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
            if !report.watches.isEmpty {
                ForEach(report.watches) { workout in
                    Divider()
                    HStack {
                        Label(workout.meta.activityName, systemImage: workout.meta.resolvedKind == .route ? "figure.run" : "dumbbell")
                        Spacer()
                        Text(workout.meta.startDate, style: .time).monospacedDigit()
                    }.font(.subheadline)
                }
            }
        }
    }

    private func metric(_ title: String, _ value: String?, unit: String = "", tint: Color = .primary) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.caption).foregroundStyle(Palette.muted)
            (Text(value ?? "—").font(.title3.bold())
             + Text(value == nil || unit.isEmpty ? "" : " " + unit).font(.caption2))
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
