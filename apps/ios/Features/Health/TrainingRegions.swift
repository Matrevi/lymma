import SwiftUI
import TrainingCore

struct TrainingRegions: View {
    let regions: [FitnessReport.Region]
    @State private var rear: Bool?
    @Environment(\.dynamicTypeSize) private var size

    private var showBack: Bool { rear ?? (regions.first?.id == .back) }
    private var total: Int { regions.reduce(0) { $0 + $1.count } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            let layout = size >= .xxLarge ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 16))
            layout {
                VStack(spacing: 8) {
                    MuscleDiagram(back: showBack, regions: regions)
                        .frame(width: 114, height: 202).accessibilityHidden(true)
                    Picker("训练部位视角", selection: Binding(get: { showBack }, set: { rear = $0 })) {
                        Text("正面").tag(false)
                        Text("背面").tag(true)
                    }.adaptiveSegments(size).frame(maxWidth: 146, minHeight: 44)
                }
                VStack(alignment: .leading, spacing: 12) {
                    Text("主要训练部位").font(.headline)
                    if regions.isEmpty {
                        Text("暂无可分析的动作").font(.subheadline).foregroundStyle(Palette.muted)
                    }
                    ForEach(regions) { region in
                        DisclosureGroup {
                            ForEach(region.movements) { movement in
                                Text("\(movement.title) · \(movement.sets.count) 组")
                                    .font(.footnote).foregroundStyle(Palette.muted)
                                    .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 3)
                            }
                        } label: {
                            VStack(spacing: 6) {
                                HStack {
                                    Text(region.title)
                                    Spacer(minLength: 3)
                                    Text(Double(region.count) / Double(max(1, total)), format: .percent.precision(.fractionLength(0)))
                                        .monospacedDigit().bold()
                                }
                                ProgressView(value: Double(region.count), total: Double(max(1, total)))
                                    .tint(Palette.honey)
                            }
                            .font(.subheadline).frame(minHeight: 44)
                            .accessibilityElement(children: .combine)
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            Text("按动作估算。占比根据可归类的已确认组数计算。")
                .font(.footnote).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// MuscleMap 轮廓转换为 SwiftUI 路径，许可见资源目录的 lymma-musclemap-license.txt。
struct MuscleDiagram: View {
    let back: Bool
    let regions: [FitnessReport.Region]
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

    var body: some View {
        let shapes = Self.outlines[back ? "back" : "front"] ?? [:]
        let peak = Double(regions.first?.count ?? 1)
        let dark = scheme == .dark
        Canvas { context, size in
            let scale = min(size.width / 727, size.height / 1280)
            context.translateBy(x: (size.width - 727 * scale) / 2, y: (size.height - 1280 * scale) / 2)
            context.scaleBy(x: scale, y: scale)
            for key in shapes.keys.sorted() {
                guard let path = shapes[key] else { continue }
                let region = Self.zone(key).flatMap { id in regions.first { $0.id == id } }
                let amount = Double(region?.count ?? 0) / max(1, peak)
                let neutral = Color(white: dark ? 0.38 : 0.87)
                let active = Color(red: 0.98, green: 0.71 - 0.29 * amount, blue: 0.18)
                let fill = amount > 0 ? active : neutral
                context.fill(path, with: .linearGradient(Gradient(colors: [fill.opacity(0.68), fill]),
                                                         startPoint: CGPoint(x: path.boundingRect.minX, y: path.boundingRect.minY),
                                                         endPoint: CGPoint(x: path.boundingRect.maxX, y: path.boundingRect.maxY)))
                context.stroke(path, with: .color(amount > 0 ? Color.orange : Palette.muted.opacity(0.64)), lineWidth: 2.6)
            }
        }
    }
}
