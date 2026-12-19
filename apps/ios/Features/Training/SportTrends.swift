import Charts
import SwiftUI
import TrainingCore

struct SportTrends: View {
    let today: Date
    let records: [SavedSet]?
    let compact: Bool
    @Environment(FrontendSession.self) private var session
    @Environment(\.phoneRuntime) private var runtime
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var range = 7
    @State private var metric = SportMetric.duration
    @State private var selected: Int?
    @State private var detail: SportMetric?
    @State private var sources = false
    @State private var liveSnapshot: TrainingTrendsSnapshot?
    @State private var recentIntakeKcal7d: [Double] = []
    @State private var refreshNonce = UUID()

    var body: some View {
        let history = SportHistory(
            today: today,
            records: records,
            fixtures: session.previewContent,
            liveSnapshot: session.previewContent ? nil : liveSnapshot
        )
        let layout = size >= .xxLarge ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        VStack(spacing: compact ? 9 : 12) {
            SectionHeading(title: "历史趋势") {
                TrendRangePicker(days: $range)
            }
            .padding(.horizontal, 4)
            layout {
                ForEach([SportMetric.weight, .fat]) { metric in
                    bodyCard(metric, points: history.points(metric, days: range))
                }
            }
            trainingCard(history)
            musclesCard(history.muscles(days: range), emptyJournal: history.hasNoTraining(days: range))
            if let plateau = plateauAssessment(history: history) {
                plateauCard(plateau)
            }
            Button { sources = true } label: {
                Label("数据来源", systemImage: "info.circle").font(.subheadline).frame(minHeight: 44)
            }.foregroundStyle(Palette.muted)
        }
        .sensoryFeedback(.selection, trigger: range) { _, _ in session.preferences.haptics }
        .sensoryFeedback(.selection, trigger: metric) { _, _ in session.preferences.haptics }
        .sheet(item: $detail) { value in
            BodyTrendDetail(
                metric: value,
                history: history,
                today: today,
                days: range,
                bodyMetricsStore: session.previewContent ? nil : runtime?.bodyMetricsStore,
                onSaved: { refreshNonce = UUID() }
            )
        }
        .task(id: "\(range)-\(SportDates.key(today))-\(records?.count ?? -1)-\(refreshNonce.uuidString)") {
            guard !session.previewContent, let runtime else {
                liveSnapshot = nil
                recentIntakeKcal7d = []
                return
            }
            liveSnapshot = try? await runtime.analytics.trends(today: today, windowDays: range)
            let keys7 = TrainingAnalyticsEngine.windowDateKeys(endingAt: SportDates.key(today), count: 7)
            var intakes: [Double] = []
            for key in keys7 {
                if let summary = try? await runtime.nutritionStore.optionalDailySummary(for: key),
                   let kcal = summary.totalKcal, kcal > 0 {
                    intakes.append(kcal)
                }
            }
            recentIntakeKcal7d = intakes
        }
        .sheet(isPresented: $sources) {
            NavigationStack {
                List {
                    Section("本机训练日记") {
                        Text("训练天数按日期去重，动作次数只统计已确认的最新记录。计划和草稿不计入。")
                    }
                    Section("身体与训练图表") {
                        if session.previewContent {
                            Text("体重、体脂率、时长、负重和肌群使用独立的合成数据，仅用于体验图表，不属于个人测量记录。")
                        } else {
                            Text("未接入的指标保持空白。")
                        }
                        Text("负重训练量为各组合计外部负重乘次数之和。未填重量的动作不参与。每组只统计一个主练部位。")
                    }
                }
                .navigationTitle("数据来源").navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("完成") { sources = false } }
            }
            .presentationDetents([.medium, .large])
        }
    }

    private func bodyCard(_ metric: SportMetric, points: [SportPoint]) -> some View {
        let latest = points.last { $0.value != nil }
        return Button { detail = metric } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(metric.rawValue).font(.headline)
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption.weight(.medium)).foregroundStyle(Palette.muted)
                }
                TrendNumber(metric: metric, value: latest?.value)
                BodyCurve(points: points, metric: metric)
                    .frame(height: compact ? 38 : 48).padding(.top, compact ? 0 : 4).accessibilityHidden(true)
            }
            .sportCard()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(metric.rawValue)
        .accessibilityValue(latest.map { $0.label + "，" + metric.formatted($0.value) + metric.unit } ?? "暂无记录")
        .accessibilityHint("查看趋势和明细")
        .accessibilityIdentifier(metric == .weight ? "weightTrend" : "fatTrend")
    }

    private func trainingCard(_ history: SportHistory) -> some View {
        let points = history.points(metric, days: range)
        let values = points.compactMap(\.value)
        let current = points.first { $0.id == selected }
        let total = values.isEmpty && !history.hasNoTraining(days: range) ? nil : values.reduce(0, +)
        let value = current == nil ? total : current?.value
        return VStack(alignment: .leading, spacing: 2) {
            HStack {
                Menu {
                    Picker("训练指标", selection: $metric) {
                        ForEach(SportMetric.allCases.filter { !$0.isBody }) { item in
                            Text(item.rawValue).tag(item)
                        }
                    }
                } label: {
                    HStack(spacing: 7) {
                        Text(metric.rawValue).font(.headline)
                        Image(systemName: "chevron.down").font(.caption.bold())
                    }.frame(minHeight: 44)
                }
                .buttonStyle(.plain).accessibilityIdentifier("sportMetric")
                Spacer(minLength: 2)
                if let current {
                    Button { selected = nil } label: {
                        HStack {
                            Text(current.label).font(.subheadline)
                            Image(systemName: "xmark.circle.fill")
                        }.frame(minHeight: 44)
                    }.buttonStyle(.plain).foregroundStyle(Palette.muted)
                        .accessibilityHint("返回区间合计")
                        .accessibilityIdentifier("clearSportPoint")
                }
            }
            TrendNumber(metric: metric, value: value)
                .padding(.top, compact ? -6 : 0)
                .accessibilityIdentifier("trendReading")
            TrainingBars(points: points, metric: metric, compact: compact, selection: $selected)
                .id("\(range)-\(metric.rawValue)")
                .background(alignment: .center) {
                    if values.isEmpty {
                        Text(history.journalAvailable ? "暂无记录" : "暂时无法读取日记")
                            .font(.subheadline).foregroundStyle(Palette.muted)
                            .padding(.bottom, 20)
                    }
                }
                .padding(.top, compact ? 4 : 8)
        }
        .padding(.top, compact ? -12 : -8)
        .sportCard()
        .onChange(of: metric) { selected = nil }
        .onChange(of: range) { selected = nil }
        .onChange(of: SportDates.key(today)) { selected = nil }
    }

    private func musclesCard(_ muscles: [SportHistory.Muscle], emptyJournal: Bool) -> some View {
        let peak = Double(muscles.map(\.sets).max() ?? 1)
        let names = muscles.isEmpty ? ["胸", "肩", "背", "核心", "腿", "臂"] : muscles.map(\.name)
        let zoneSets: [AvatarMuscleZone: Int] = Dictionary(
            uniqueKeysWithValues: AvatarMuscleZone.allCases.map { zone in
                let label = MuscleZoneSetCount.label(for: zone)
                return (zone, muscles.first { $0.name == label }?.sets ?? 0)
            }
        )
        let balance = TrainingInsightEngine.evaluateMuscleBalance(zoneSets: zoneSets)
        let weakLabels = Set(balance.undertrainedZones.map(MuscleZoneSetCount.label(for:)))

        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Text("主练部位").font(.headline)
                Spacer()
                if !weakLabels.isEmpty {
                    Button {
                        let list = balance.undertrainedZones.prefix(3).map(MuscleZoneSetCount.label(for:)).joined(separator: "、")
                        session.conversation.askMochi("我近 \(range) 天\(list)练得偏少，帮我分析薄弱肌群并安排补强计划")
                    } label: {
                        Label("问墨驰补强", systemImage: "sparkles")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Palette.ink)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(Palette.sun, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("askMochiWeakMuscles")
                }
            }
            if !weakLabels.isEmpty {
                let weakSummary = balance.undertrainedZones.prefix(3).map(MuscleZoneSetCount.label(for:)).joined(separator: "、")
                Text("薄弱肌群提示：近 \(range) 天「\(weakSummary)」训练刺激偏少，可适当补充拉/推/下肢平衡。")
                    .font(.caption)
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("weakMuscleBanner")
            }
            ForEach(names, id: \.self) { name in
                let sets = muscles.first { $0.name == name }?.sets ?? (emptyJournal ? 0 : nil)
                let isWeak = weakLabels.contains(name)
                HStack(spacing: 10) {
                    HStack(spacing: 4) {
                        Text(name).font(.subheadline)
                        if isWeak {
                            Text("薄弱")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.orange)
                                .padding(.horizontal, 5).padding(.vertical, 2)
                                .background(Color.orange.opacity(0.15), in: Capsule())
                        }
                    }
                    .frame(minWidth: isWeak ? 68 : 38, alignment: .leading)
                    GeometryReader { g in
                        Capsule().fill(Palette.muted.opacity(0.12))
                        Capsule().fill(isWeak ? Color.orange.opacity(0.75) : Palette.sun)
                            .frame(width: g.size.width * Double(sets ?? 0) / peak)
                            .animation(reduceMotion ? nil : .snappy(duration: 0.35), value: sets)
                    }.frame(height: 9)
                    Text("\(sets.map(String.init) ?? "—") 组").font(.subheadline.weight(.medium))
                        .monospacedDigit().frame(minWidth: 52, alignment: .trailing)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(name + (isWeak ? "，薄弱肌群" : ""))
            }
        }.sportCard()
    }

    private func plateauAssessment(history: SportHistory) -> FatLossPlateauAssessment? {
        let weightPoints = history.points(.weight, days: 30)
        let fatPoints = history.points(.fat, days: 30)
        let hasAnyBodyData = weightPoints.contains { $0.value != nil } || fatPoints.contains { $0.value != nil }
        guard hasAnyBodyData else { return nil }

        var byDate: [String: (weight: Double?, fat: Double?)] = [:]
        for pt in weightPoints where pt.value != nil {
            let key = SportDates.key(pt.date)
            var cur = byDate[key] ?? (nil, nil)
            cur.weight = pt.value
            byDate[key] = cur
        }
        for pt in fatPoints where pt.value != nil {
            let key = SportDates.key(pt.date)
            var cur = byDate[key] ?? (nil, nil)
            cur.fat = pt.value
            byDate[key] = cur
        }
        let bodyInputs = byDate.map { key, val in
            DailyBodyMetricInput(localDate: key, weightKg: val.weight, bodyFatPercent: val.fat)
        }
        let trainingDays14 = history.points(.days, days: 30).suffix(14).compactMap(\.value).filter { $0 > 0 }.count
        return TrainingInsightEngine.evaluatePlateau(
            todayLocalDate: SportDates.key(today),
            bodyMetrics: bodyInputs,
            activeTrainingDaysLast14: trainingDays14,
            recentDailyIntakeKcal: recentIntakeKcal7d,
            dailyCalorieGoal: session.food.goal
        )
    }

    private func plateauCard(_ assessment: FatLossPlateauAssessment) -> some View {
        let badgeColor: Color = switch assessment.status {
        case .suspectedPlateau: .orange
        case .progressing: Palette.success
        case .rebounding: .pink
        case .insufficientData: Palette.muted
        }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Label("减脂趋势洞察", systemImage: "waveform.path.ecg")
                    .font(.headline)
                Text(assessment.status.displayBadge)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(badgeColor)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(badgeColor.opacity(0.14), in: Capsule())
                Spacer(minLength: 4)
            }
            Text(assessment.headline)
                .font(.subheadline)
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(assessment.actionableTips.prefix(2), id: \.self) { tip in
                HStack(alignment: .top, spacing: 6) {
                    Text("•").foregroundStyle(Palette.honey)
                    Text(tip).font(.caption).foregroundStyle(Color.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Button {
                session.conversation.askMochi("帮我分析一下最近的减脂平台期趋势，并给我定制今天的健康餐和调整建议")
            } label: {
                Label("让墨驰分析破局", systemImage: "sparkles")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .actionSurface(in: Capsule(), tint: Palette.sun, interactive: true)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("askMochiPlateau")
        }
        .sportCard()
        .accessibilityIdentifier("plateauInsightCard")
    }
}

private struct TrendRangePicker: View {
    @Binding var days: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var size
    @Namespace private var selection

    var body: some View {
        if size >= .xxLarge {
            Picker("趋势范围", selection: $days) {
                ForEach([7, 30, 90], id: \.self) { Text("\($0)天").tag($0) }
            }.pickerStyle(.menu)
        } else {
            HStack(spacing: 0) {
                ForEach([7, 30, 90], id: \.self) { value in
                    let active = value == days
                    Button {
                        withAnimation(reduceMotion ? nil : .spring(duration: 0.33, bounce: 0.17)) { days = value }
                    } label: {
                        Text("\(value)天").font(.subheadline.weight(active ? .bold : .regular))
                            .frame(minWidth: 54, minHeight: 34)
                            .background {
                                if active {
                                    Capsule().fill(.background)
                                        .shadow(color: .black.opacity(0.10), radius: 4, y: 2)
                                        .matchedGeometryEffect(id: "range", in: selection)
                                }
                            }
                            .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("trendRange.\(value)")
                    .accessibilityAddTraits(active ? .isSelected : [])
                }
            }
            .padding(.horizontal, 5)
            .actionSurface()
        }
    }
}

private struct TrendNumber: View {
    let metric: SportMetric
    let value: Double?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(metric.formatted(value))
                .font(.system(.title, design: .rounded, weight: .bold)).monospacedDigit()
                .contentTransition(reduceMotion ? .identity : .numericText(value: value ?? 0))
                .animation(reduceMotion ? nil : .snappy(duration: 0.28), value: value)
            Text(metric.unit).font(.body.bold())
        }
        .accessibilityElement(children: .combine)
    }
}

private extension View {
    func sportCard() -> some View {
        frame(maxWidth: .infinity, alignment: .leading)
            .padding(15)
            .background(Palette.group, in: .rect(cornerRadius: 20))
            .contentShape(.rect(cornerRadius: 20))
    }
}

/// 叠层只用于折线下方的实底图形。缺测把曲线拆段，避免跨缺口连线。
private struct BodyCurve: View {
    let points: [SportPoint]
    let metric: SportMetric
    var selected: Int?
    @Environment(\.colorScheme) private var scheme

    private var color: Color {
        if metric == .weight { return scheme == .dark ? Palette.sun : Color(red: 0.95, green: 0.59, blue: 0.02) }
        return scheme == .dark ? Color.mint : Color(red: 0.04, green: 0.62, blue: 0.51)
    }

    private struct Sample: Identifiable {
        let id: Int
        let value: Double
        let series: Int
    }

    private var samples: [Sample] {
        var series = 0
        return points.compactMap { point in
            guard let value = point.value else { series += 1; return nil }
            return Sample(id: point.id, value: value, series: series)
        }
    }

    var body: some View {
        let readings = samples
        let low = (readings.map(\.value).min() ?? 0) - 0.16
        let high = (readings.map(\.value).max() ?? 0) + 0.16
        let current = selected ?? readings.last?.id
        Chart(readings) { sample in
            AreaMark(x: .value("日期", sample.id), yStart: .value("下界", low),
                     yEnd: .value(metric.rawValue, sample.value), series: .value("连续记录", sample.series))
                .interpolationMethod(.monotone)
                .foregroundStyle(LinearGradient(colors: [color.opacity(0.34), color.opacity(0.015)],
                                                startPoint: .top, endPoint: .bottom))
            LineMark(x: .value("日期", sample.id), y: .value(metric.rawValue, sample.value),
                     series: .value("连续记录", sample.series))
                .interpolationMethod(.monotone)
                .lineStyle(StrokeStyle(lineWidth: 2.3, lineCap: .round)).foregroundStyle(color)
            if current == sample.id {
                PointMark(x: .value("日期", sample.id), y: .value(metric.rawValue, sample.value))
                    .foregroundStyle(color).symbolSize(68)
                PointMark(x: .value("日期", sample.id), y: .value(metric.rawValue, sample.value))
                    .foregroundStyle(Palette.group).symbolSize(18)
            }
        }
        .chartYAxis(.hidden).chartXAxis(.hidden).chartLegend(.hidden)
        .chartXScale(domain: 0...max(1, points.count - 1))
        .chartYScale(domain: low...high)
        .background {
            if readings.isEmpty {
                GeometryReader { proxy in
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: proxy.size.height / 2))
                        path.addLine(to: CGPoint(x: proxy.size.width, y: proxy.size.height / 2))
                    }
                    .stroke(color.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                }
            }
        }
        .padding(.horizontal, 4)
    }
}

private struct BodyTrendDetail: View {
    let metric: SportMetric
    let history: SportHistory
    let today: Date
    @State var days: Int
    var bodyMetricsStore: LocalBodyMetricsStore? = nil
    var onSaved: () -> Void = {}
    @State private var selected: Int?
    @State private var enteringValue = false
    @State private var inputText = ""
    @State private var saveError: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let points = history.points(metric, days: days)
        let readings = points.filter { $0.value != nil }
        let current = readings.first { $0.id == selected } ?? readings.last
        NavigationStack {
            List {
                Section {
                    TrendRangePicker(days: $days).frame(maxWidth: .infinity)
                    VStack(alignment: .leading, spacing: 12) {
                        Text(current?.label ?? "暂无记录").font(.headline)
                        TrendNumber(metric: metric, value: current?.value)
                        BodyCurve(points: points, metric: metric, selected: current?.id)
                            .frame(height: 160)
                            .chartXSelection(value: $selected)
                            .accessibilityHidden(true)
                        HStack {
                            Text(readings.first?.label ?? points.first?.label ?? "")
                            Spacer()
                            Text(readings.last?.label ?? points.last?.label ?? "")
                        }.font(.caption).foregroundStyle(Palette.muted)
                    }.padding(.vertical, 10)
                }
                if !readings.isEmpty {
                    Section("测量记录") {
                        ForEach(readings.reversed()) { point in
                            Button { selected = point.id } label: {
                                HStack {
                                    Text(point.label)
                                    Spacer()
                                    Text(metric.formatted(point.value) + " " + metric.unit)
                                        .monospacedDigit()
                                    if current?.id == point.id {
                                        Image(systemName: "checkmark").foregroundStyle(Palette.success)
                                    }
                                }.frame(minHeight: 44).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }
            .onChange(of: days) { selected = nil }
            .navigationTitle(metric.rawValue + "趋势")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if bodyMetricsStore != nil {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("记录") {
                            inputText = current?.value.map { metric.formatted($0) } ?? ""
                            enteringValue = true
                        }
                        .accessibilityIdentifier("recordBodyMetric")
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }.accessibilityIdentifier("closeTrend")
                }
            }
            .alert("记录今日\(metric.rawValue)（\(metric.unit)）", isPresented: $enteringValue) {
                TextField(metric == .weight ? "例如 68.5" : "例如 18.2", text: $inputText)
                    .keyboardType(.decimalPad)
                Button("取消", role: .cancel) {}
                Button("保存") { saveTodayMetric() }
            } message: {
                Text("保存到本机隔离体征库，立即更新趋势曲线。")
            }
            .alert("未能保存", isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })) {
                Button("好") { saveError = nil }
            } message: { Text(saveError ?? "") }
        }
    }

    private func saveTodayMetric() {
        guard let store = bodyMetricsStore else { return }
        let normalized = inputText.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "，", with: ".")
        guard let value = Double(normalized), value.isFinite else {
            saveError = "请输入有效数字。"
            return
        }
        let comps = SportDates.calendar.dateComponents([.year, .month, .day], from: today)
        let dateKey = String(format: "%04d-%02d-%02d", comps.year ?? 2026, comps.month ?? 1, comps.day ?? 1)
        Task {
            do {
                if metric == .weight {
                    _ = try await store.saveWeight(value, for: dateKey)
                } else {
                    _ = try await store.saveBodyFatPercent(value, for: dateKey)
                }
                await MainActor.run {
                    onSaved()
                    dismiss()
                }
            } catch {
                await MainActor.run {
                    saveError = metric == .weight ? "体重需在 10–400 kg 之间。" : "体脂率需在 1–80% 之间。"
                }
            }
        }
    }
}

private struct TrainingBars: View {
    let points: [SportPoint]
    let metric: SportMetric
    let compact: Bool
    @Binding var selection: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var size
    @State private var raised = false

    var body: some View {
        let peak = max(1, points.compactMap(\.value).max() ?? 1)
        let height: CGFloat = compact ? 56 : 72
        let last = points.count - 1
        let ticks = size >= .xxLarge ? [0, last] :
            points.count == 7 ? Array(0...last) : [0, last / 3, last * 2 / 3, last]
        VStack(spacing: 6) {
            GeometryReader { proxy in
                let slot = proxy.size.width / CGFloat(points.count)
                let width = slot * (points.count <= 7 ? 0.53 : 0.64)
                HStack(alignment: .bottom, spacing: 0) {
                    ForEach(points) { point in
                        let active = selection == point.id
                        let level = CGFloat((point.value ?? 0) / peak)
                        VStack(spacing: 0) {
                            Spacer(minLength: 0)
                            if point.value != nil {
                                RoundedRectangle(cornerRadius: min(5, width * 0.3))
                                    .fill(active ? Palette.honey : Palette.sun)
                                    .frame(width: width, height: height * level)
                                    .scaleEffect(x: 1, y: raised || reduceMotion ? 1 : 0, anchor: .bottom)
                                    .animation(reduceMotion ? nil : .spring(duration: 0.41, bounce: 0.12)
                                        .delay(Double(point.id) * 0.14 / Double(points.count)), value: raised)
                                    .opacity(selection == nil || active ? 1 : 0.38)
                            } else if active {
                                Image(systemName: "minus").font(.caption).foregroundStyle(Palette.muted)
                            }
                        }
                        .frame(width: slot, height: height)
                    }
                }
                .frame(width: proxy.size.width, height: height)
                .contentShape(Rectangle())
                .onTapGesture { position in
                    let index = min(last, max(0, Int(position.x / max(slot, 1))))
                    selection = selection == index ? nil : index
                }
            }
            .frame(height: height)
            .onAppear { raised = true }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(metric.rawValue + "柱状图")
            .accessibilityValue(selection.flatMap { value in
                points.first { $0.id == value }.map { $0.label + "，" + metric.formatted($0.value) + metric.unit }
            } ?? "按日期查看")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: selection = min(last, (selection ?? -1) + 1)
                case .decrement: selection = max(0, (selection ?? points.count) - 1)
                @unknown default: break
                }
            }
            .accessibilityIdentifier("sportBars")
            HStack(spacing: 0) {
                ForEach(ticks, id: \.self) { index in
                    let date = index == last ? points[index].end : points[index].date
                    if index > 0 && ticks.count < 7 { Spacer(minLength: 2) }
                    Text("\(SportDates.calendar.component(.month, from: date))/\(SportDates.calendar.component(.day, from: date))")
                        .font(.caption2.weight(.medium)).monospacedDigit()
                        .foregroundStyle(Palette.muted)
                        .frame(maxWidth: ticks.count == 7 ? .infinity : nil)
                }
            }.accessibilityHidden(true)
        }
    }
}
