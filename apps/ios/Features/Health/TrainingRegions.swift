import SwiftUI
import TrainingCore

private extension FitnessReport.MuscleProgress.Level {
    var tint: Color {
        switch self {
        case .green: Color(red: 0.14, green: 0.72, blue: 0.42)
        case .yellow: Color(red: 0.97, green: 0.79, blue: 0.06)
        case .orange: Color(red: 1.00, green: 0.51, blue: 0.12)
        case .red: Color(red: 0.93, green: 0.22, blue: 0.24)
        }
    }
}

private extension FitnessReport.MuscleProgress {
    var label: String {
        switch source {
        case .reference: "训练度"
        case .recorded: "近 7 天训练度"
        case .noData: "暂无训练度"
        case .unavailable: "日记暂不可用"
        }
    }

    var note: String {
        switch source {
        case .reference: "按各部位的训练组数计算，12 组为满刻度。"
        case .recorded: "按近 7 天已确认的主练组数估算，12 组为满刻度。"
        case .noData: "这段时间暂无肌群训练记录。"
        case .unavailable: "训练日记暂不可用，请稍后再试。"
        }
    }
}

private extension FitnessReport.MuscleProgress.Zone {
    var reading: String { percent.map { String($0) + "%" } ?? "—" }
    var spokenReading: String {
        guard let level else { return "暂无读数" }
        return reading + "，" + level.title + (count.map { "，\($0) 组" } ?? "")
    }
}

/// 详情只保留部位切换和动作来源，完整人体图放在健康首页。
struct RegionPicker: View {
    let progress: FitnessReport.MuscleProgress
    let selected: AvatarMuscleZone?
    let select: (AvatarMuscleZone) -> Void
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let columns = size.isAccessibilitySize ? 1 : size >= .xLarge ? 2 : 3
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: columns), spacing: 8) {
            ForEach(progress.zones) { zone in
                let active = zone.id == selected
                Button {
                    select(zone.id)
                } label: {
                    HStack(spacing: 5) {
                        Circle().fill(zone.level?.tint ?? Palette.muted.opacity(0.3)).frame(width: 9, height: 9)
                        Text(zone.title).font(.subheadline.weight(.medium))
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(active ? Palette.sun : Palette.homeCanvas, in: .rect(cornerRadius: 12))
                    .foregroundStyle(active ? Palette.ink : Color.primary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(zone.title)
                .accessibilityValue(progress.label + "，" + zone.spokenReading)
                .accessibilityAddTraits(active ? .isSelected : [])
                .accessibilityIdentifier("analysisRegion." + zone.id.rawValue)
            }
        }
    }
}

struct TrainingRegions: View {
    let progress: FitnessReport.MuscleProgress
    let selected: AvatarMuscleZone?
    let select: (AvatarMuscleZone) -> Void
    @State private var rear: Bool?
    @Environment(\.dynamicTypeSize) private var size

    private var showBack: Bool { rear ?? (selected == .back) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("训练部位").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 4)
                Text((progress.isRestDay ? "休息日 · " : "") + progress.label).font(.subheadline).foregroundStyle(Palette.muted)
            }
            let layout = size >= .xLarge ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 10))
            layout {
                VStack(spacing: 4) {
                    MuscleDiagram(back: showBack, zones: progress.zones, selected: selected, select: select)
                        .frame(maxWidth: 145).frame(height: 246).accessibilityHidden(true)
                    Picker("训练部位视角", selection: Binding(get: { showBack }, set: { rear = $0 })) {
                        Text("正面").tag(false)
                        Text("背面").tag(true)
                    }.adaptiveSegments(size).frame(maxWidth: 152, minHeight: 44)
                }
                .frame(maxWidth: size >= .xLarge ? .infinity : 140)
                VStack(spacing: 4) {
                    ForEach(progress.zones) { zone in
                        zoneButton(zone)
                    }
                }
                .frame(maxWidth: .infinity)
            }
            if progress.source == .reference || progress.source == .recorded {
                let levels = FitnessReport.MuscleProgress.Level.allCases
                let columns = size.isAccessibilitySize ? 2 : 4
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: columns), spacing: 8) {
                    ForEach(levels, id: \.title) { level in
                        HStack(spacing: 5) {
                            Circle().fill(level.tint).frame(width: 10, height: 10)
                            Text(level.title).font(.caption)
                        }
                    }
                }
            }
            Text(progress.note).font(.footnote).foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .onChange(of: selected) { rear = nil }
    }

    private func zoneButton(_ zone: FitnessReport.MuscleProgress.Zone) -> some View {
        let active = selected == zone.id
        return Button {
            rear = nil
            select(zone.id)
        } label: {
            HStack(spacing: 5) {
                Circle().fill(zone.level?.tint ?? Palette.muted.opacity(0.3)).frame(width: 10, height: 10)
                Text(zone.title).font(.subheadline.weight(.medium))
                Spacer(minLength: 0)
                if let level = zone.level {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(level.title)
                        if let count = zone.count { Text("\(count) 组") }
                    }
                    .font(.caption).foregroundStyle(Palette.muted).monospacedDigit()
                }
                Text(zone.reading).font(.subheadline.bold()).monospacedDigit()
            }
            .padding(.horizontal, 8).frame(minHeight: 44)
            .background(active ? Palette.homeCanvas : Color.clear, in: .rect(cornerRadius: 12))
            .overlay { if active { RoundedRectangle(cornerRadius: 12).stroke(.tint, lineWidth: 1.5) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(zone.title)
        .accessibilityValue(zone.spokenReading)
        .accessibilityHint("查看对应动作")
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier("healthRegion." + zone.id.rawValue)
    }
}

/// MuscleMap 轮廓转换为 SwiftUI 路径，许可见资源目录的 lymma-musclemap-license.txt。
struct MuscleDiagram: View {
    let back: Bool
    let zones: [FitnessReport.MuscleProgress.Zone]
    let selected: AvatarMuscleZone?
    let select: (AvatarMuscleZone) -> Void
    @Environment(\.colorScheme) private var scheme

    static let outlines: [String: [String: Path]] = {
        guard let url = Bundle.main.url(forResource: "lymma-muscle-paths", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let drawing = try? JSONDecoder().decode([String: [String: String]].self, from: data) else { return [:] }
        return drawing.mapValues { parts in parts.compactMapValues { Path($0) } }
    }()

    private static func zone(_ part: String) -> AvatarMuscleZone? {
        switch part {
        case "chest", "upperChest", "lowerChest": .chest
        case "frontDeltoid", "deltoids", "rearDeltoid", "rotatorCuff": .shoulders
        case "upperBack", "lowerBack", "trapezius", "upperTrapezius", "lowerTrapezius", "rhomboids": .back
        case "abs", "serratus", "obliques", "upperAbs", "lowerAbs": .abs
        case "biceps", "triceps", "forearm": .arms
        case "gluteal", "adductors", "hamstring", "calves", "hipFlexors", "innerQuad", "outerQuad",
             "quadriceps", "tibialis": .legs
        default: nil
        }
    }

    /// 点击位置按绘制时的同一缩放和居中偏移逆变换，重叠时取最上层肌群。
    static func hit(at point: CGPoint, size: CGSize, back: Bool) -> AvatarMuscleZone? {
        let scale = min(size.width / 727, size.height / 1280)
        guard scale > 0, let shapes = outlines[back ? "back" : "front"] else { return nil }
        let local = CGPoint(x: (point.x - (size.width - 727 * scale) / 2) / scale,
                            y: (point.y - (size.height - 1280 * scale) / 2) / scale)
        for key in shapes.keys.sorted().reversed() where shapes[key]?.contains(local) == true {
            if let id = zone(key) { return id }
        }
        return nil
    }

    var body: some View {
        let shapes = Self.outlines[back ? "back" : "front"] ?? [:]
        let neutral = Color(white: scheme == .dark ? 0.36 : 0.87)
        GeometryReader { proxy in
            Canvas { context, size in
                let scale = min(size.width / 727, size.height / 1280)
                context.translateBy(x: (size.width - 727 * scale) / 2, y: (size.height - 1280 * scale) / 2)
                context.scaleBy(x: scale, y: scale)
                for key in shapes.keys.sorted() {
                    guard let path = shapes[key] else { continue }
                    let id = Self.zone(key)
                    let tint = zones.first { $0.id == id }?.level?.tint ?? (zones.isEmpty && id == selected ? Palette.honey : neutral)
                    let active = id != nil && id == selected
                    context.fill(path, with: .color(tint))
                    context.stroke(path, with: .color(active ? .primary : Palette.group), lineWidth: active ? 6 : 3)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { point in
                if let zone = Self.hit(at: point, size: proxy.size, back: back) { select(zone) }
            }
        }
    }
}
