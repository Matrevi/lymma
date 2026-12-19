import SwiftUI
import WidgetKit

// MARK: - 入口 Bundle

@main
struct LymmaWatchWidgetBundle: WidgetBundle {
    var body: some Widget {
        LymmaLaunchWidget()
        LymmaStrengthWidget()
    }
}

// MARK: - 静态时间线（零后台刷新耗电，无需 App Groups）

struct LymmaWidgetEntry: TimelineEntry, Sendable {
    let date: Date
}

struct LymmaStaticProvider: TimelineProvider, Sendable {
    func placeholder(in context: Context) -> LymmaWidgetEntry {
        LymmaWidgetEntry(date: .now)
    }

    func getSnapshot(in context: Context, completion: @escaping (LymmaWidgetEntry) -> Void) {
        completion(LymmaWidgetEntry(date: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<LymmaWidgetEntry>) -> Void) {
        completion(Timeline(entries: [LymmaWidgetEntry(date: .now)], policy: .never))
    }
}

private enum LymmaWidgetDeepLink {
    static let open = URL(string: "lymma://open")
    static let strength = URL(string: "lymma://start/strength")
}

// MARK: - 品牌色板（OLED 深色表盘专用，对应 assets/brand/lymma-symbol-dark.svg）

private enum WidgetBrandColor {
    /// #F6B24D
    static let pony = Color(red: 246.0 / 255.0, green: 178.0 / 255.0, blue: 77.0 / 255.0)
    /// #CEAAFF
    static let scarf = Color(red: 206.0 / 255.0, green: 170.0 / 255.0, blue: 255.0 / 255.0)
    /// #FFE1A5
    static let cream = Color(red: 255.0 / 255.0, green: 225.0 / 255.0, blue: 165.0 / 255.0)
    /// #39203E
    static let eye = Color(red: 57.0 / 255.0, green: 32.0 / 255.0, blue: 62.0 / 255.0)
}

// MARK: - 官方深色 Q 版小马矢量图形（严格对齐 assets/brand/lymma-symbol-dark.svg）

private struct SymbolCanvasTransform {
    let scale: CGFloat
    let originX: CGFloat
    let originY: CGFloat

    static let viewBoxWidth: CGFloat = 1110.0
    static let viewBoxHeight: CGFloat = 1070.0

    init(in rect: CGRect) {
        let fitScale = min(rect.width / Self.viewBoxWidth, rect.height / Self.viewBoxHeight)
        self.scale = fitScale
        self.originX = rect.midX - (Self.viewBoxWidth * fitScale) * 0.5
        self.originY = rect.midY - (Self.viewBoxHeight * fitScale) * 0.5
    }

    /// 对应 SVG 两层变换：scale(1.2) + translate(-92, -170)。
    func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(
            x: originX + (x - 92.0) * 1.2 * scale,
            y: originY + (y - 170.0) * 1.2 * scale
        )
    }

    func radius(_ r: CGFloat) -> CGFloat {
        r * 1.2 * scale
    }
}

private struct PonyBodyShape: Shape {
    let includeEyeCutout: Bool

    func path(in rect: CGRect) -> Path {
        let t = SymbolCanvasTransform(in: rect)
        var path = Path()
        // #pony-L
        path.move(to: t.point(623, 375))
        path.addCurve(to: t.point(662, 187), control1: t.point(620, 317), control2: t.point(620, 244))
        path.addQuadCurve(to: t.point(682, 188), control: t.point(672, 173))
        path.addCurve(to: t.point(701, 311), control1: t.point(704, 222), control2: t.point(714, 269))
        path.addQuadCurve(to: t.point(765, 319), control: t.point(734, 310))
        path.addCurve(to: t.point(878, 222), control1: t.point(788, 271), control2: t.point(831, 238))
        path.addQuadCurve(to: t.point(894, 236), control: t.point(897, 216))
        path.addCurve(to: t.point(844, 373), control1: t.point(885, 303), control2: t.point(866, 342))
        path.addLine(to: t.point(838, 410))
        path.addLine(to: t.point(817, 475))
        path.addCurve(to: t.point(897, 576), control1: t.point(832, 522), control2: t.point(856, 548))
        path.addCurve(to: t.point(855, 686), control1: t.point(956, 616), control2: t.point(915, 693))
        path.addQuadCurve(to: t.point(750, 647), control: t.point(799, 680))
        path.addLine(to: t.point(690, 829))
        path.addQuadCurve(to: t.point(699, 841), control: t.point(686, 841))
        path.addLine(to: t.point(928, 841))
        path.addCurve(to: t.point(997, 950), control1: t.point(990, 841), control2: t.point(1017, 888))
        path.addLine(to: t.point(990, 971))
        path.addQuadCurve(to: t.point(894, 1049), control: t.point(965, 1049))
        path.addLine(to: t.point(453, 1049))
        path.addCurve(to: t.point(384, 941), control1: t.point(391, 1049), control2: t.point(363, 1003))
        path.addLine(to: t.point(623, 375))
        path.closeSubpath()

        if includeEyeCutout {
            // 在单色 / 着色表盘下用 even-odd 规则在轮廓内直接镂空眼睛并保留高光点
            path.move(to: t.point(733, 560))
            path.addCurve(to: t.point(675, 550), control1: t.point(728, 608), control2: t.point(669, 602))
            path.addCurve(to: t.point(733, 560), control1: t.point(680, 506), control2: t.point(738, 511))
            path.closeSubpath()

            let glintCenter = t.point(715, 542)
            let glintR = t.radius(10)
            path.addEllipse(in: CGRect(
                x: glintCenter.x - glintR,
                y: glintCenter.y - glintR,
                width: glintR * 2,
                height: glintR * 2
            ))
        }
        return path
    }
}

private struct PonyScarfShape: Shape {
    func path(in rect: CGRect) -> Path {
        let t = SymbolCanvasTransform(in: rect)
        var path = Path()
        // #mane-m
        path.move(to: t.point(532, 403))
        path.addCurve(to: t.point(604, 376), control1: t.point(550, 385), control2: t.point(570, 380))
        path.addCurve(to: t.point(841, 400), control1: t.point(679, 367), control2: t.point(776, 377))
        path.addQuadCurve(to: t.point(859, 456), control: t.point(874, 412))
        path.addQuadCurve(to: t.point(815, 486), control: t.point(846, 499))
        path.addCurve(to: t.point(569, 461), control1: t.point(739, 455), control2: t.point(630, 447))
        path.addQuadCurve(to: t.point(536, 489), control: t.point(545, 466))
        path.addLine(to: t.point(500, 584))
        path.addCurve(to: t.point(443, 625), control1: t.point(490, 612), control2: t.point(471, 625))
        path.addQuadCurve(to: t.point(418, 589), control: t.point(404, 625))
        path.addLine(to: t.point(460, 478))
        path.addCurve(to: t.point(415, 485), control1: t.point(472, 446), control2: t.point(432, 441))
        path.addLine(to: t.point(378, 584))
        path.addCurve(to: t.point(321, 625), control1: t.point(368, 612), control2: t.point(350, 625))
        path.addQuadCurve(to: t.point(296, 589), control: t.point(282, 625))
        path.addLine(to: t.point(338, 478))
        path.addCurve(to: t.point(295, 485), control1: t.point(351, 444), control2: t.point(315, 444))
        path.addLine(to: t.point(270, 537))
        path.addCurve(to: t.point(105, 578), control1: t.point(229, 626), control2: t.point(151, 642))
        path.addQuadCurve(to: t.point(110, 570), control: t.point(98, 567))
        path.addCurve(to: t.point(196, 512), control1: t.point(144, 578), control2: t.point(171, 558))
        path.addLine(to: t.point(222, 464))
        path.addCurve(to: t.point(340, 383), control1: t.point(250, 412), control2: t.point(289, 383))
        path.addQuadCurve(to: t.point(405, 422), control: t.point(392, 383))
        path.addCurve(to: t.point(532, 403), control1: t.point(447, 374), control2: t.point(506, 369))
        path.closeSubpath()
        return path
    }
}

private struct PonyInnerEarsShape: Shape {
    func path(in rect: CGRect) -> Path {
        let t = SymbolCanvasTransform(in: rect)
        var path = Path()
        // #inner-ears
        path.move(to: t.point(650, 324))
        path.addQuadCurve(to: t.point(669, 230), control: t.point(642, 280))
        path.addQuadCurve(to: t.point(675, 317), control: t.point(686, 275))
        path.closeSubpath()

        path.move(to: t.point(797, 328))
        path.addQuadCurve(to: t.point(863, 263), control: t.point(821, 284))
        path.addQuadCurve(to: t.point(825, 339), control: t.point(851, 308))
        path.closeSubpath()
        return path
    }
}

private struct PonyEyeShape: Shape {
    func path(in rect: CGRect) -> Path {
        let t = SymbolCanvasTransform(in: rect)
        var path = Path()
        // #eye
        path.move(to: t.point(733, 560))
        path.addCurve(to: t.point(675, 550), control1: t.point(728, 608), control2: t.point(669, 602))
        path.addCurve(to: t.point(733, 560), control1: t.point(680, 506), control2: t.point(738, 511))
        path.closeSubpath()
        return path
    }
}

private struct PonyEyeHighlightShape: Shape {
    func path(in rect: CGRect) -> Path {
        let t = SymbolCanvasTransform(in: rect)
        let center = t.point(715, 542)
        let r = t.radius(10)
        return Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
    }
}

private struct PonyMuzzleShape: Shape {
    func path(in rect: CGRect) -> Path {
        let t = SymbolCanvasTransform(in: rect)
        var path = Path()
        // #muzzle
        path.move(to: t.point(897, 576))
        path.addCurve(to: t.point(855, 686), control1: t.point(956, 616), control2: t.point(915, 693))
        path.addQuadCurve(to: t.point(812, 676), control: t.point(833, 684))
        path.addCurve(to: t.point(897, 576), control1: t.point(812, 621), control2: t.point(847, 584))
        path.closeSubpath()
        return path
    }
}

struct LymmaWidgetPonyMark: View {
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        ZStack {
            if renderingMode == .fullColor {
                PonyBodyShape(includeEyeCutout: false)
                    .fill(WidgetBrandColor.pony, style: FillStyle(eoFill: true))
                    .widgetAccentable()
                PonyScarfShape()
                    .fill(WidgetBrandColor.scarf, style: FillStyle(eoFill: true))
                    .widgetAccentable()
                PonyInnerEarsShape()
                    .fill(WidgetBrandColor.cream, style: FillStyle(eoFill: true))
                PonyEyeShape()
                    .fill(WidgetBrandColor.eye, style: FillStyle(eoFill: true))
                PonyEyeHighlightShape()
                    .fill(Color.white)
                PonyMuzzleShape()
                    .fill(WidgetBrandColor.cream, style: FillStyle(eoFill: true))
            } else {
                PonyBodyShape(includeEyeCutout: true)
                    .fill(WidgetBrandColor.pony, style: FillStyle(eoFill: true))
                    .widgetAccentable()
                PonyInnerEarsShape()
                    .fill(Color.white.opacity(0.28), style: FillStyle(eoFill: true))
                PonyMuzzleShape()
                    .fill(Color.white.opacity(0.28), style: FillStyle(eoFill: true))
                PonyScarfShape()
                    .fill(Color.white.opacity(0.95), style: FillStyle(eoFill: true))
            }
        }
        .aspectRatio(SymbolCanvasTransform.viewBoxWidth / SymbolCanvasTransform.viewBoxHeight, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

// MARK: - 小组件 1：Lymma 快捷入口

struct LymmaLaunchWidget: Widget {
    let kind = "LymmaLaunchWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: LymmaStaticProvider()) { entry in
            LymmaLaunchWidgetView(entry: entry)
        }
        .configurationDisplayName("Lymma 快捷入口")
        .description("抬腕一键打开 Lymma 开始训练。")
        .supportedFamilies([
            .accessoryCircular,
            .accessoryCorner,
            .accessoryRectangular,
            .accessoryInline
        ])
    }
}

private struct LymmaLaunchWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: LymmaWidgetEntry

    var body: some View {
        content
            .widgetURL(LymmaWidgetDeepLink.open)
            .containerBackground(.black, for: .widget)
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                LymmaWidgetPonyMark()
                    .padding(6)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("打开 Lymma")

        case .accessoryCorner:
            ZStack {
                AccessoryWidgetBackground()
                LymmaWidgetPonyMark()
                    .padding(5)
            }
            .widgetLabel {
                Text("Lymma")
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("打开 Lymma")

        case .accessoryRectangular:
            HStack(spacing: 8) {
                LymmaWidgetPonyMark()
                    .frame(width: 34, height: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Lymma")
                        .font(.headline)
                        .foregroundStyle(WidgetBrandColor.pony)
                        .widgetAccentable()
                        .lineLimit(1)
                    Text("开始训练")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("打开 Lymma 开始训练")

        case .accessoryInline:
            Label("Lymma 开始训练", systemImage: "dumbbell.fill")
                .accessibilityLabel("打开 Lymma 开始训练")

        @unknown default:
            LymmaWidgetPonyMark()
                .padding(6)
                .accessibilityLabel("打开 Lymma")
        }
    }
}

// MARK: - 小组件 2：Lymma 力量训练直达

struct LymmaStrengthWidget: Widget {
    let kind = "LymmaStrengthWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: LymmaStaticProvider()) { entry in
            LymmaStrengthWidgetView(entry: entry)
        }
        .configurationDisplayName("Lymma 力量训练")
        .description("直达 Lymma 力量训练计时与计次。")
        .supportedFamilies([
            .accessoryCircular,
            .accessoryRectangular
        ])
    }
}

private struct LymmaStrengthWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: LymmaWidgetEntry

    var body: some View {
        content
            .widgetURL(LymmaWidgetDeepLink.strength)
            .containerBackground(.black, for: .widget)
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 1) {
                    LymmaWidgetPonyMark()
                        .frame(width: 24, height: 24)
                    Text("力量")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(WidgetBrandColor.pony)
                        .widgetAccentable()
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .padding(4)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("开始 Lymma 力量训练")

        case .accessoryRectangular:
            HStack(spacing: 8) {
                LymmaWidgetPonyMark()
                    .frame(width: 34, height: 34)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Image(systemName: "dumbbell.fill")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(WidgetBrandColor.pony)
                            .widgetAccentable()
                        Text("力量训练")
                            .font(.headline)
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    }
                    Text("轻点立即计时计次")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("开始 Lymma 力量训练")

        default:
            LymmaWidgetPonyMark()
                .padding(6)
                .accessibilityLabel("开始 Lymma 力量训练")
        }
    }
}
