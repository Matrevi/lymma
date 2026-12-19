import SwiftUI

struct TrainingYearView: View {
    let records: [SavedSet]?
    let today: Date
    let profileDays: [Date: TrainingIntensity]
    @State private var selection: Int?
    @State private var selectedMonth: Int?
    @Environment(\.dynamicTypeSize) private var size

    private var calendar: Calendar { Calendar(identifier: .gregorian) }
    private var currentYear: Int { calendar.component(.year, from: today) }
    private var years: [Int] {
        let past = (records ?? []).map { calendar.component(.year, from: $0.draft.finishedAt) }
        return Set((currentYear - 4)...currentYear).union(past.filter { $0 <= currentYear }).sorted(by: >)
    }

    var body: some View {
        let year = selection ?? currentYear
        let model = TrainingYear(year: year, today: today, records: records, profileDays: profileDays)
        let count = model.count?.description ?? "—"
        let stacked = size >= .xxLarge
        let header = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 6))
        VStack(alignment: .leading, spacing: 8) {
            header {
                Text("已自律 \(Text(count).font(.system(.title2, design: .rounded, weight: .bold)).monospacedDigit()) 天")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("trainingYearTotal")
                if !stacked { Spacer(minLength: 0) }
                Menu {
                    Picker("选择年份", selection: Binding(get: { year }, set: { selection = $0 })) {
                        ForEach(years, id: \.self) { value in
                            Text(verbatim: "\(value) 年").tag(value)
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(verbatim: "\(year) 年").font(.subheadline.weight(.medium))
                        Image(systemName: "chevron.down").font(.caption.weight(.semibold))
                    }
                    .padding(.horizontal, 14).frame(minHeight: 44)
                    .actionSurface(interactive: true)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("选择年份")
                .accessibilityValue(Text(verbatim: "\(year) 年"))
                .accessibilityIdentifier("trainingYearPicker")
            }
            YearGrid(model: model) { selectedMonth = $0 }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("全年训练强度")
                .accessibilityHint("按月份查看每天的记录量")
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("trainingYearChart")
                .accessibilityAction { selectedMonth = calendar.component(.month, from: today) }
        }
        .padding(.horizontal, 14).padding(.top, 8).padding(.bottom, 13)
        .background(Palette.group, in: .rect(cornerRadius: 24))
        .sheet(isPresented: Binding(get: { selectedMonth != nil }, set: { if !$0 { selectedMonth = nil } })) {
            TrainingMonthView(model: model, month: selectedMonth ?? 1)
                .presentationDetents([.medium, .large])
        }
    }
}

private struct YearGrid: View {
    let model: TrainingYear
    let open: (Int) -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiate
    @State private var width: CGFloat = 0

    var body: some View {
        VStack(spacing: 6) {
            Canvas { context, size in
                let pitch = size.width / CGFloat(model.columns)
                let edge = max(1, pitch - 1.1)
                for (index, day) in model.days.enumerated() {
                    let offset = index + model.leading
                    let rect = CGRect(x: CGFloat(offset / 7) * pitch + 0.55, y: CGFloat(offset % 7) * pitch + 0.55,
                                      width: edge, height: edge)
                    let tile = Path(roundedRect: rect, cornerRadius: edge * 0.26)
                    let level = day.level
                    let color = level.fill(dark: scheme == .dark)
                    if level == .missing || level == .learning {
                        context.stroke(tile, with: .color(color), lineWidth: 0.85)
                    } else {
                        context.fill(tile, with: .color(color))
                    }
                    if contrast == .increased, level != .future {
                        context.stroke(tile, with: .color(.primary.opacity(0.45)), lineWidth: 0.6)
                    }
                    if differentiate, let band = level.band {
                        let height = (edge - 1) * CGFloat(band) / 4
                        let mark = CGRect(x: rect.midX - 0.7, y: rect.maxY - height - 0.5, width: 1.4, height: height)
                        context.fill(Path(mark), with: .color(level == .high ? .white : Palette.ink))
                    }
                }
            }
            .aspectRatio(CGFloat(model.columns) / 7, contentMode: .fit)
            HStack(spacing: 0) {
                ForEach(1...12, id: \.self) { month in
                    if month > 1 { Spacer(minLength: 0) }
                    Text("\(month)月").font(.caption2).lineLimit(1)
                }
            }
            .dynamicTypeSize(...DynamicTypeSize.large)
            .foregroundStyle(Palette.muted)
        }
        .frame(minHeight: 44)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .contentShape(Rectangle())
        .onTapGesture { point in open(model.month(at: point.x / max(1, width))) }
    }
}

private struct TrainingMonthView: View {
    let model: TrainingYear
    @State var month: Int
    @State private var selectedDay: Date?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        NavigationStack {
            List {
                DisclosureGroup("强度如何估算") {
                    Text("用今天各动作的次数，分别和此前 28 天做过同一动作的日次数中位数比较，再取比值的中位数。至少需要 3 天可比较的记录。颜色反映个人训练量变化，未计入负重、时长或心率。")
                        .font(.callout).foregroundStyle(Palette.muted)
                }
                ForEach(model.days.filter { $0.month == month }) { day in
                    let selected = selectedDay == day.date
                    Button {
                        selectedDay = day.date
                    } label: {
                        HStack(spacing: 12) {
                            RoundedRectangle(cornerRadius: 4)
                                .fill(day.level.fill(dark: scheme == .dark))
                                .frame(width: 15, height: 15)
                                .overlay {
                                    if selected {
                                        RoundedRectangle(cornerRadius: 6).stroke(.primary, lineWidth: 1).padding(-3)
                                    }
                                }
                            Text(day.date, format: .dateTime.month().day().weekday())
                            Spacer()
                            Text(day.level.label).foregroundStyle(Palette.muted)
                        }
                        .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Menu {
                        Picker("选择月份", selection: $month) {
                            ForEach(1...12, id: \.self) { Text("\($0) 月").tag($0) }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Text(verbatim: "\(model.year) 年 \(month) 月").font(.headline)
                            Image(systemName: "chevron.down").font(.caption.bold())
                        }
                        .foregroundStyle(.primary)
                        .frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("trainingMonthPicker")
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭", systemImage: "xmark") { dismiss() }
                        .accessibilityIdentifier("closeTrainingMonth")
                }
            }
        }
    }
}

private extension TrainingIntensity {
    var label: String {
        switch self {
        case .missing: "未读取"
        case .future: "尚未到达"
        case .rest: "无训练"
        case .learning: "积累中"
        case .light: "轻量"
        case .moderate: "适中"
        case .strong: "较高"
        case .high: "高"
        }
    }

    var band: Int? {
        switch self {
        case .light: 1
        case .moderate: 2
        case .strong: 3
        case .high: 4
        default: nil
        }
    }

    func fill(dark: Bool) -> Color {
        switch self {
        case .missing: .primary.opacity(0.24)
        case .future: .primary.opacity(dark ? 0.065 : 0.035)
        case .rest: .primary.opacity(dark ? 0.16 : 0.085)
        case .learning: dark ? Palette.sun : Palette.honey
        case .light: Palette.sun.opacity(dark ? 0.52 : 0.39)
        case .moderate: Palette.sun
        case .strong: Palette.honey
        case .high: dark ? Color(red: 0.91, green: 0.40, blue: 0.07) : Palette.amber
        }
    }
}
