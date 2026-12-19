import SwiftUI

// MARK: - 官方深色小马标志几何与动画时间线（watchOS OLED 专用，对应 assets/brand/lymma-symbol-dark.svg 与 lymma-wordmark-dark.svg）

/// 冷启动动画每一帧的确定性采样状态（纯值类型，便于单元测试与 60 fps 无分配绘制）。
struct LymmaLaunchFrameState: Equatable {
    struct Rig: Equatable {
        let headAngleDeg: Double
        let headShiftX: Double
        let headArcY: Double
        let earLagDeg: Double
        let earPerkDeg: Double
        let squashY: Double

        static let neutral = Rig(
            headAngleDeg: 0,
            headShiftX: 0,
            headArcY: 0,
            earLagDeg: 0,
            earPerkDeg: 0,
            squashY: 1
        )
    }

    struct LetterState: Equatable {
        let opacity: Double
        let offsetY: Double
    }

    let time: Double
    let glowOpacity: Double
    let ponyAlpha: Double
    let riseY: Double
    let centerShiftX: Double
    let rig: Rig
    let gazeX: Double
    let gazeY: Double
    let eyeScaleY: Double
    let scarfVisible: Bool
    let scarfRevealSpan: Double
    let scarfLeftEdge: Double
    let scarfMaskWidth: Double
    let scarfTailProgress: Double
    let scarfWaveTime: Double
    let scarfFlutterAmp: Double
    let wordmarkLetters: [LetterState]
}

/// 纯确定性矢量与时间线引擎：静止时与官方深色 SVG 顶点完全一致，零外部依赖。
enum LymmaLaunchTimeline {
    /// 主体动画时长（2.90 s，在 2.89 s 处呈现完整定格态，随后由 RootView 接管 0.40 s 放大淡出，总长 3.30 s）。
    static let activeDuration: Double = 2.90
    static let transitionDuration: Double = 0.40
    static let totalDuration: Double = activeDuration + transitionDuration

    enum PathCommand {
        case move(Double, Double)
        case line(Double, Double)
        case quad(Double, Double, Double, Double)
        case cubic(Double, Double, Double, Double, Double, Double)
        case close
    }

    // 官方 assets/brand/lymma-symbol-dark.svg 矢量命令（长直线颈边三等分为等价三次曲线，静止时完全重合，探头时柔性弯曲）
    static let ponyCommands: [PathCommand] = [
        .move(623, 375),
        .cubic(620, 317, 620, 244, 662, 187),
        .quad(672, 173, 682, 188),
        .cubic(704, 222, 714, 269, 701, 311),
        .quad(734, 310, 765, 319),
        .cubic(788, 271, 831, 238, 878, 222),
        .quad(897, 216, 894, 236),
        .cubic(885, 303, 866, 342, 844, 373),
        .line(838, 410),
        .line(817, 475),
        .cubic(832, 522, 856, 548, 897, 576),
        .cubic(956, 616, 915, 693, 855, 686),
        .quad(799, 680, 750, 647),
        .cubic(730, 707.7, 710, 768.3, 690, 829),
        .quad(686, 841, 699, 841),
        .line(928, 841),
        .cubic(990, 841, 1017, 888, 997, 950),
        .line(990, 971),
        .quad(965, 1049, 894, 1049),
        .line(453, 1049),
        .cubic(391, 1049, 363, 1003, 384, 941),
        .cubic(463.7, 752.3, 543.3, 563.7, 623, 375),
        .close
    ]

    static let innerEarsCommands: [PathCommand] = [
        .move(650, 324),
        .quad(642, 280, 669, 230),
        .quad(686, 275, 675, 317),
        .close,
        .move(797, 328),
        .quad(821, 284, 863, 263),
        .quad(851, 308, 825, 339),
        .close
    ]

    static let muzzleCommands: [PathCommand] = [
        .move(897, 576),
        .cubic(956, 616, 915, 693, 855, 686),
        .quad(833, 684, 812, 676),
        .cubic(812, 621, 847, 584, 897, 576),
        .close
    ]

    static let eyeCommands: [PathCommand] = [
        .move(733, 560),
        .cubic(728, 608, 669, 602, 675, 550),
        .cubic(680, 506, 738, 511, 733, 560),
        .close
    ]

    static let maneCommands: [PathCommand] = [
        .move(532, 403),
        .cubic(550, 385, 570, 380, 604, 376),
        .cubic(679, 367, 776, 377, 841, 400),
        .quad(874, 412, 859, 456),
        .quad(846, 499, 815, 486),
        .cubic(739, 455, 630, 447, 569, 461),
        .quad(545, 466, 536, 489),
        .line(500, 584),
        .cubic(490, 612, 471, 625, 443, 625),
        .quad(404, 625, 418, 589),
        .line(460, 478),
        .cubic(472, 446, 432, 441, 415, 485),
        .line(378, 584),
        .cubic(368, 612, 350, 625, 321, 625),
        .quad(282, 625, 296, 589),
        .line(338, 478),
        .cubic(351, 444, 315, 444, 295, 485),
        .line(270, 537),
        .cubic(229, 626, 151, 642, 105, 578),
        .quad(98, 567, 110, 570),
        .cubic(144, 578, 171, 558, 196, 512),
        .line(222, 464),
        .cubic(250, 412, 289, 383, 340, 383),
        .quad(392, 383, 405, 422),
        .cubic(447, 374, 506, 369, 532, 403),
        .close
    ]

    // 官方 assets/brand/lymma-wordmark-dark.svg 5 个字母矢量路径
    static let wordmarkLetters: [(baseX: Double, cmds: [PathCommand])] = [
        (0, [
            .move(0, 25), .quad(0, 3, 23, 3), .line(51, 3), .quad(72, 3, 72, 25),
            .line(72, 170), .line(132, 170), .quad(153, 170, 153, 190), .line(153, 209),
            .quad(153, 232, 131, 232), .line(27, 232), .quad(0, 232, 0, 204), .close
        ]),
        (165, [
            .move(0, 83), .quad(0, 61, 22, 61), .line(46, 61), .quad(68, 61, 68, 83),
            .line(68, 147), .cubic(68, 192, 115, 182, 115, 143), .line(115, 83),
            .quad(115, 61, 137, 61), .line(161, 61), .quad(183, 61, 183, 83),
            .line(183, 213), .cubic(183, 276, 143, 316, 77, 316),
            .cubic(39, 316, 7, 300, -8, 273), .quad(-14, 260, 0, 264),
            .cubic(73, 286, 114, 262, 115, 215), .cubic(106, 226, 89, 235, 65, 235),
            .quad(0, 235, 0, 162), .close
        ]),
        (364, [
            .move(0, 137), .cubic(0, 89, 32, 57, 85, 57), .quad(127, 57, 146, 82),
            .cubic(178, 43, 293, 41, 293, 137), .line(293, 210), .quad(293, 232, 271, 232),
            .line(247, 232), .quad(225, 232, 225, 210), .line(225, 140),
            .cubic(225, 106, 181, 107, 181, 142), .line(181, 210), .quad(181, 232, 159, 232),
            .line(134, 232), .quad(112, 232, 112, 210), .line(112, 140),
            .cubic(112, 106, 68, 107, 68, 142), .line(68, 210), .quad(68, 232, 46, 232),
            .line(22, 232), .quad(0, 232, 0, 210), .close
        ]),
        (673, [
            .move(0, 137), .cubic(0, 89, 32, 57, 85, 57), .quad(127, 57, 146, 82),
            .cubic(178, 43, 293, 41, 293, 137), .line(293, 210), .quad(293, 232, 271, 232),
            .line(247, 232), .quad(225, 232, 225, 210), .line(225, 140),
            .cubic(225, 106, 181, 107, 181, 142), .line(181, 210), .quad(181, 232, 159, 232),
            .line(134, 232), .quad(112, 232, 112, 210), .line(112, 140),
            .cubic(112, 106, 68, 107, 68, 142), .line(68, 210), .quad(68, 232, 46, 232),
            .line(22, 232), .quad(0, 232, 0, 210), .close
        ]),
        (982, [
            .move(0, 150), .cubic(0, 88, 41, 57, 101, 57), .quad(140, 57, 168, 65),
            .quad(187, 70, 187, 87), .line(187, 210), .quad(187, 232, 165, 232),
            .line(145, 232), .quad(125, 232, 123, 213), .cubic(89, 257, 0, 241, 0, 150), .close,
            .move(120, 117), .cubic(98, 110, 68, 117, 68, 149),
            .cubic(68, 191, 120, 187, 120, 142), .close
        ])
    ]

    // MARK: - 缓动与骨骼变形

    @inline(__always) static func clamp01(_ v: Double) -> Double { max(0, min(1, v)) }
    @inline(__always) static func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }

    @inline(__always) static func smoothstep(_ t: Double) -> Double {
        let c = clamp01(t)
        return c * c * (3 - 2 * c)
    }

    @inline(__always) static func smootherstep(_ t: Double) -> Double {
        let c = clamp01(t)
        return c * c * c * (c * (c * 6 - 15) + 10)
    }

    @inline(__always) static func easeOutCubic(_ t: Double) -> Double {
        let c = clamp01(t)
        return 1 - pow(1 - c, 3)
    }

    @inline(__always) static func easeOutBack(_ t: Double, overshoot: Double = 0.85) -> Double {
        let c = clamp01(t) - 1
        return 1 + (overshoot + 1) * c * c * c + overshoot * c * c
    }

    private static func sampleHeadMotion(_ u: Double) -> (angleDeg: Double, shiftX: Double, arcY: Double) {
        if u < 0.44 {
            let p = easeOutCubic(u / 0.44)
            return (lerp(-4.0, -12.5, p), lerp(-10.0, -28.0, p), -12.0 * sin(p * .pi))
        } else if u < 0.66 {
            // 好奇左望停顿一拍，带极轻呼吸微动
            let p = (u - 0.44) / 0.22
            return (-12.5 - 1.2 * sin(p * .pi), -28.0 - 3.0 * sin(p * .pi), -3.0 * sin(p * .pi))
        } else if u < 1.08 {
            // 经过中间轻微低头蓄力，走柔和弧线探向右方
            let p = smootherstep((u - 0.66) / 0.42)
            return (lerp(-12.5, 10.5, p), lerp(-28.0, 24.0, p), 20.0 * sin(p * .pi))
        } else if u < 1.30 {
            // 右望停顿 + 轻眨眼
            let p = (u - 1.08) / 0.22
            return (10.5 + 1.0 * sin(p * .pi), 24.0 + 2.5 * sin(p * .pi), -4.0 * sin(p * .pi))
        } else if u < 1.58 {
            // 回正蓄力微抬头，准备迎接微风
            let p = smootherstep((u - 1.30) / 0.28)
            return (lerp(10.5, 0.0, p), lerp(24.0, 0.0, p), -14.0 * sin(p * .pi))
        } else if u < 2.15 {
            // 围巾向左展开时顺势前倾迎风
            let p = (u - 1.58) / 0.57
            return (3.2 * sin(p * .pi), 5.0 * sin(p * .pi), -8.0 * sin(p * .pi))
        } else {
            let p = u - 2.15
            let env = 1.0 - smoothstep((u - 2.80) / 0.35)
            return (1.1 * sin(p * 3.8) * env, 0.0, -5.0 * sin(p * 3.8) * env)
        }
    }

    @inline(__always)
    private static func rotateAround(_ x: Double, _ y: Double, px: Double, py: Double, rad: Double) -> (Double, Double) {
        let c = cos(rad)
        let s = sin(rad)
        let dx = x - px
        let dy = y - py
        return (px + dx * c - dy * s, py + dx * s + dy * c)
    }

    /// 柔颈骨骼顶点变形：L 底座（y >= 845）稳固不动，仅脖颈柔性弯曲、脸部无畸变、双耳滞后随动。
    static func deformPonyPoint(_ ox: Double, _ oy: Double, rig: LymmaLaunchFrameState.Rig) -> CGPoint {
        var x = ox
        var y = oy

        if oy < 370.0 {
            let earW = smoothstep((370.0 - oy) / 145.0)
            let pivotX = ox < 740.0 ? 668.0 : 825.0
            let pivotY = 345.0
            let perk = ox < 740.0 ? -rig.earPerkDeg : rig.earPerkDeg
            let earRad = ((rig.earLagDeg + perk) * .pi / 180.0) * earW
            (x, y) = rotateAround(x, y, px: pivotX, py: pivotY, rad: earRad)
        }

        if oy < 845.0 {
            let neckW = smootherstep((845.0 - oy) / 260.0)
            let rad = (rig.headAngleDeg * .pi / 180.0) * neckW
            (x, y) = rotateAround(x, y, px: 665.0, py: 835.0, rad: rad)
            x += rig.headShiftX * neckW
            y += rig.headArcY * neckW
        }

        if rig.squashY != 1.0 {
            let sx = 1.0 / sqrt(rig.squashY)
            x = 690.0 + (x - 690.0) * sx
            y = 1049.0 + (y - 1049.0) * rig.squashY
        }

        return CGPoint(x: x, y: y)
    }

    static func buildPath(_ commands: [PathCommand], transform: (Double, Double) -> CGPoint) -> Path {
        var path = Path()
        for cmd in commands {
            switch cmd {
            case .move(let x, let y):
                path.move(to: transform(x, y))
            case .line(let x, let y):
                path.addLine(to: transform(x, y))
            case .quad(let cx, let cy, let x, let y):
                path.addQuadCurve(to: transform(x, y), control: transform(cx, cy))
            case .cubic(let c1x, let c1y, let c2x, let c2y, let x, let y):
                path.addCurve(to: transform(x, y), control1: transform(c1x, c1y), control2: transform(c2x, c2y))
            case .close:
                path.closeSubpath()
            }
        }
        return path
    }

    /// 围巾/发带双谐波丝绸行波路径：额头段（x >= 545）锁死于小马额颈，尾端（x < 545）向左抽出并随风轻飘。
    static func buildManePath(
        tailProgress: Double,
        waveTime: Double,
        flutterAmp: Double,
        rig: LymmaLaunchFrameState.Rig
    ) -> Path {
        let anchorX = 545.0
        let tipX = 98.0
        let span = anchorX - tipX
        return buildPath(maneCommands) { ox, oy in
            var x = ox
            var y = oy
            if ox < anchorX {
                let u = clamp01((anchorX - ox) / span)
                let localReveal = smootherstep((tailProgress - u * 0.45) / 0.55)
                let stretch = 0.24 + 0.76 * localReveal
                x = anchorX - (anchorX - ox) * stretch

                let unfurlLift = -28.0 * (1.0 - localReveal) * pow(u, 1.15)
                let w = pow(u, 1.38)
                let p1 = waveTime * 6.8 - u * 4.3
                let p2 = waveTime * 10.9 - u * 7.2 + 0.85
                let dyWave = flutterAmp * w * (0.74 * sin(p1) + 0.26 * sin(p2))
                let dxWave = flutterAmp * 0.22 * pow(u, 1.55) * (0.75 * cos(p1) + 0.25 * cos(p2))

                x += dxWave
                y += unfurlLift + dyWave
            }
            return deformPonyPoint(x, y, rig: rig)
        }
    }

    static func sample(at rawTime: Double) -> LymmaLaunchFrameState {
        let u = max(0.0, min(activeDuration, rawTime))
        let glowOpacity = smootherstep(u / 0.65)
        let head = sampleHeadMotion(u)
        let headLag = sampleHeadMotion(max(0.0, u - 0.085))
        let earLagDeg = (headLag.angleDeg - head.angleDeg) * 0.95

        let perkLeft = 4.5 * exp(-pow((u - 0.48) / 0.14, 2.0))
        let perkRight = 6.0 * exp(-pow((u - 1.16) / 0.14, 2.0))
        let perkWind = 3.5 * exp(-pow((u - 1.66) / 0.18, 2.0))
        let earPerkDeg = perkLeft + perkRight + perkWind

        let riseP = easeOutBack(clamp01(u / 0.44), overshoot: 0.85)
        let riseY = lerp(690.0, 0.0, riseP)
        let landSquash = 1.0
            - 0.055 * exp(-pow((u - 0.42) / 0.11, 2.0))
            + 0.030 * exp(-pow((u - 0.56) / 0.10, 2.0))

        let rig = LymmaLaunchFrameState.Rig(
            headAngleDeg: head.angleDeg,
            headShiftX: head.shiftX,
            headArcY: head.arcY,
            earLagDeg: earLagDeg,
            earPerkDeg: earPerkDeg,
            squashY: landSquash
        )

        let scarfUnfurlP = clamp01((u - 1.44) / 0.68)
        let centerShiftX = lerp(-118.0, 0.0, smootherstep(clamp01(scarfUnfurlP / 0.88)))
        let ponyAlpha = smootherstep(u / 0.18)

        let gazeX = clamp01(u / 1.55) < 1.0 ? head.angleDeg * 0.72 : 0.0
        let gazeY = head.arcY * 0.12
        let blinkCenter = 1.18
        let blinkHalf = 0.085
        var eyeScaleY = 1.0
        if abs(u - blinkCenter) < blinkHalf {
            let b = abs(u - blinkCenter) / blinkHalf
            eyeScaleY = 0.08 + 0.92 * smootherstep(b)
        }

        let scarfVisible = u >= 1.40
        let scarfRevealSpan: Double
        let scarfLeftEdge: Double
        let scarfMaskWidth: Double
        let scarfTailProgress: Double
        let scarfFlutterAmp: Double

        if scarfVisible {
            let scarfRaw = clamp01((u - 1.40) / 0.72)
            scarfRevealSpan = smootherstep(scarfRaw) * 1080.0
            scarfLeftEdge = 900.0 - scarfRevealSpan
            scarfMaskWidth = scarfRevealSpan + 50.0
            scarfTailProgress = clamp01((scarfRaw - 0.18) / 0.82)

            let flutterPhase = clamp01((u - 2.12) / 0.78)
            if u < 2.12 {
                scarfFlutterAmp = lerp(12.0, 27.0, smootherstep(scarfTailProgress))
            } else {
                let gust = 1.0 + 0.16 * sin(flutterPhase * .pi)
                let settle = 1.0 - 0.58 * smootherstep((flutterPhase - 0.62) / 0.38)
                scarfFlutterAmp = 26.0 * gust * settle
            }
        } else {
            scarfRevealSpan = 0
            scarfLeftEdge = 900
            scarfMaskWidth = 0
            scarfTailProgress = 0
            scarfFlutterAmp = 0
        }

        let wmStart = 2.02
        let letters: [LymmaLaunchFrameState.LetterState] = (0..<wordmarkLetters.count).map { idx in
            let lp = clamp01((u - (wmStart + Double(idx) * 0.058)) / 0.36)
            return LymmaLaunchFrameState.LetterState(
                opacity: smootherstep(lp),
                offsetY: lerp(34.0, 0.0, easeOutCubic(lp))
            )
        }

        return LymmaLaunchFrameState(
            time: u,
            glowOpacity: glowOpacity,
            ponyAlpha: ponyAlpha,
            riseY: riseY,
            centerShiftX: centerShiftX,
            rig: rig,
            gazeX: gazeX,
            gazeY: gazeY,
            eyeScaleY: eyeScaleY,
            scarfVisible: scarfVisible,
            scarfRevealSpan: scarfRevealSpan,
            scarfLeftEdge: scarfLeftEdge,
            scarfMaskWidth: scarfMaskWidth,
            scarfTailProgress: scarfTailProgress,
            scarfWaveTime: max(0.0, u - 1.40),
            scarfFlutterAmp: scarfFlutterAmp,
            wordmarkLetters: letters
        )
    }
}

// MARK: - 开始页迷你小马标志（深色 OLED 版，取代早期太阳图标）

/// 开始页标题左侧的官方深色小马标志；开启微风时发带极轻柔拂动，减弱动态效果或 Always-On 时纯静态零开销。
struct LymmaPonyMark: View {
    var size: CGFloat = 26
    var animated: Bool

    var body: some View {
        Group {
            if animated {
                TimelineView(.animation(minimumInterval: 1.0 / 24.0)) { context in
                    let waveTime = context.date.timeIntervalSinceReferenceDate * 0.55
                    ponyCanvas(waveTime: waveTime, flutterAmp: 9.0)
                }
            } else {
                ponyCanvas(waveTime: 0, flutterAmp: 0)
            }
        }
        .frame(width: size, height: size * (1070.0 / 1110.0))
        .accessibilityHidden(true)
    }

    private func ponyCanvas(waveTime: Double, flutterAmp: Double) -> some View {
        Canvas { context, canvasSize in
            var ctx = context
            ctx.scaleBy(x: canvasSize.width / 1110.0, y: canvasSize.height / 1070.0)
            ctx.scaleBy(x: 1.2, y: 1.2)
            ctx.translateBy(x: -92.0, y: -170.0)

            let neutral = LymmaLaunchFrameState.Rig.neutral
            let eo = FillStyle(eoFill: true)

            ctx.fill(LymmaLaunchTimeline.buildPath(LymmaLaunchTimeline.ponyCommands) { CGPoint(x: $0, y: $1) },
                     with: .color(LymmaColor.brandPony), style: eo)
            ctx.fill(LymmaLaunchTimeline.buildPath(LymmaLaunchTimeline.innerEarsCommands) { CGPoint(x: $0, y: $1) },
                     with: .color(LymmaColor.brandCream), style: eo)
            ctx.fill(LymmaLaunchTimeline.buildPath(LymmaLaunchTimeline.muzzleCommands) { CGPoint(x: $0, y: $1) },
                     with: .color(LymmaColor.brandCream), style: eo)
            ctx.fill(LymmaLaunchTimeline.buildPath(LymmaLaunchTimeline.eyeCommands) { CGPoint(x: $0, y: $1) },
                     with: .color(LymmaColor.brandEye), style: eo)
            ctx.fill(Path(ellipseIn: CGRect(x: 705, y: 532, width: 20, height: 20)), with: .color(.white))

            let manePath = LymmaLaunchTimeline.buildManePath(
                tailProgress: 1.0,
                waveTime: waveTime,
                flutterAmp: flutterAmp,
                rig: neutral
            )
            ctx.fill(manePath, with: .color(LymmaColor.brandMane), style: eo)
        }
    }
}

// MARK: - 手表冷启动动画（纯深色 OLED 版：柔颈左右探头 → 围巾顺颈展开成 m → 双谐波微风轻飘 + 官方字标 → 过渡进入开始页）

struct LaunchSplash: View {
    let onFinish: () -> Void

    @Environment(\.isLuminanceReduced) private var lowPower
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    @State private var startedAt: Date?
    @State private var finished = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: lowPower || reduceMotion || finished)) { context in
                let elapsed: Double = {
                    if finished {
                        return LymmaLaunchTimeline.activeDuration
                    }
                    guard let startedAt else { return 0 }
                    return max(0, context.date.timeIntervalSince(startedAt))
                }()
                splashCanvas(state: LymmaLaunchTimeline.sample(at: elapsed))
            }
            .ignoresSafeArea()
        }
        .contentShape(Rectangle())
        .onTapGesture { finishOnce() }
        // 随 scenePhase 重启：刚启动（尤其是 iPhone 远程唤起）时场景常常还是非活动状态，
        // 先等最多 1 秒让它变成活动，再开始播放；等不到才跳过
        .task(id: scenePhase) {
            guard !finished, startedAt == nil else { return }
            if lowPower || reduceMotion {
                finishOnce()
                return
            }
            if scenePhase == .active {
                startedAt = Date()
                try? await Task.sleep(for: .milliseconds(Int(LymmaLaunchTimeline.activeDuration * 1000)))
                guard !Task.isCancelled else { return }
                finishOnce()
            } else {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }   // 变成活动状态会重启这个任务
                finishOnce()
            }
        }
        .onChange(of: lowPower) { _, reduced in
            if reduced { finishOnce() }
        }
        .onChange(of: reduceMotion) { _, reduced in
            if reduced { finishOnce() }
        }
        .onChange(of: scenePhase) { _, phase in
            // 仅在动画已启动后离开前台才提前结束；冷启动 .background → .inactive → .active 过渡期不误取消
            if startedAt != nil, phase != .active { finishOnce() }
        }
        .accessibilityHidden(true)
    }

    private func finishOnce() {
        guard !finished else { return }
        finished = true
        onFinish()
    }

    private func splashCanvas(state: LymmaLaunchFrameState) -> some View {
        Canvas { context, size in
            let minSide = min(size.width, size.height)
            let eo = FillStyle(eoFill: true)

            // 1. 柔和深色氛围光（不透明度 <= 20%）
            if state.glowOpacity > 0.001 {
                var glowCtx = context
                glowCtx.opacity = state.glowOpacity
                let center = CGPoint(x: size.width * 0.5, y: size.height * 0.44)
                let radius = minSide * 0.72
                let glowGradient = Gradient(stops: [
                    .init(color: LymmaColor.brandPony.opacity(0.20), location: 0.0),
                    .init(color: LymmaColor.brandMane.opacity(0.09), location: 0.46),
                    .init(color: Color.clear, location: 1.0)
                ])
                glowCtx.fill(
                    Path(CGRect(origin: .zero, size: size)),
                    with: .radialGradient(glowGradient, center: center, startRadius: 0, endRadius: radius)
                )
            }

            // 布局：适配 Series 10 46mm 及 40/41mm 小表盘
            let logoW = minSide * 0.62
            let logoH = logoW * (1070.0 / 1110.0)
            let wmW = minSide * 0.52
            let wmH = wmW * (330.0 / 1250.0)
            let gap = minSide * 0.055
            let totalH = logoH + gap + wmH
            let logoOriginX = (size.width - logoW) * 0.5
            let logoOriginY = (size.height - totalH) * 0.5

            // 2. 小马与飘动 m 围巾
            if state.ponyAlpha > 0.001 {
                var logoCtx = context
                logoCtx.translateBy(x: logoOriginX, y: logoOriginY)
                logoCtx.scaleBy(x: logoW / 1110.0, y: logoH / 1070.0)
                logoCtx.clip(to: Path(CGRect(x: -320, y: -200, width: 1760, height: 1272)))
                logoCtx.scaleBy(x: 1.2, y: 1.2)
                logoCtx.translateBy(x: -92.0 + state.centerShiftX, y: -170.0 + state.riseY)
                logoCtx.opacity = state.ponyAlpha

                logoCtx.drawLayer { layer in
                    let rig = state.rig

                    layer.fill(
                        LymmaLaunchTimeline.buildPath(LymmaLaunchTimeline.ponyCommands) {
                            LymmaLaunchTimeline.deformPonyPoint($0, $1, rig: rig)
                        },
                        with: .color(LymmaColor.brandPony),
                        style: eo
                    )
                    layer.fill(
                        LymmaLaunchTimeline.buildPath(LymmaLaunchTimeline.innerEarsCommands) {
                            LymmaLaunchTimeline.deformPonyPoint($0, $1, rig: rig)
                        },
                        with: .color(LymmaColor.brandCream),
                        style: eo
                    )
                    layer.fill(
                        LymmaLaunchTimeline.buildPath(LymmaLaunchTimeline.muzzleCommands) {
                            LymmaLaunchTimeline.deformPonyPoint($0, $1, rig: rig)
                        },
                        with: .color(LymmaColor.brandCream),
                        style: eo
                    )

                    // 眼睛跟随张望方向 + 轻眨眼
                    let eyeCenter = LymmaLaunchTimeline.deformPonyPoint(
                        704.0 + state.gazeX,
                        555.0 + state.gazeY,
                        rig: rig
                    )
                    let eyePath = LymmaLaunchTimeline.buildPath(LymmaLaunchTimeline.eyeCommands) { ox, oy in
                        let pt = LymmaLaunchTimeline.deformPonyPoint(ox + state.gazeX, oy + state.gazeY, rig: rig)
                        return CGPoint(x: pt.x, y: eyeCenter.y + (pt.y - eyeCenter.y) * CGFloat(state.eyeScaleY))
                    }
                    layer.fill(eyePath, with: .color(LymmaColor.brandEye), style: eo)

                    let glintPt = LymmaLaunchTimeline.deformPonyPoint(
                        715.0 + state.gazeX * 1.15,
                        542.0 + state.gazeY,
                        rig: rig
                    )
                    let glintY = eyeCenter.y + (glintPt.y - eyeCenter.y) * CGFloat(state.eyeScaleY)
                    let glintR = CGFloat(10.0 * max(0.15, state.eyeScaleY))
                    layer.fill(
                        Path(ellipseIn: CGRect(
                            x: glintPt.x - glintR,
                            y: glintY - glintR,
                            width: glintR * 2,
                            height: glintR * 2
                        )),
                        with: .color(.white)
                    )

                    // 淡紫围巾/发带：右至左柔边展开 + 双谐波微风飘动
                    if state.scarfVisible {
                        let manePath = LymmaLaunchTimeline.buildManePath(
                            tailProgress: state.scarfTailProgress,
                            waveTime: state.scarfWaveTime,
                            flutterAmp: state.scarfFlutterAmp,
                            rig: rig
                        )
                        layer.drawLayer { scarfLayer in
                            scarfLayer.fill(manePath, with: .color(LymmaColor.brandMane), style: eo)
                            scarfLayer.blendMode = .destinationIn
                            let maskGradient = Gradient(stops: [
                                .init(color: .white, location: 0.0),
                                .init(color: .white, location: 0.84),
                                .init(color: .clear, location: 1.0)
                            ])
                            let maskBounds = Path(CGRect(x: -240, y: 120, width: 1300, height: 680))
                            scarfLayer.fill(
                                maskBounds,
                                with: .linearGradient(
                                    maskGradient,
                                    startPoint: CGPoint(x: state.scarfLeftEdge + state.scarfMaskWidth, y: 460),
                                    endPoint: CGPoint(x: state.scarfLeftEdge, y: 460)
                                )
                            )
                        }
                    }
                }
            }

            // 3. 官方斜体 Lymma 字标逐字柔和浮现
            let wmOriginX = (size.width - wmW) * 0.5
            let wmOriginY = logoOriginY + logoH + gap
            var wmCtx = context
            wmCtx.translateBy(x: wmOriginX, y: wmOriginY)
            wmCtx.scaleBy(x: wmW / 1250.0, y: wmH / 330.0)
            wmCtx.translateBy(x: 85.0, y: 4.0)
            let skewTan = CGFloat(tan(-15.0 * Double.pi / 180.0))
            wmCtx.concatenate(CGAffineTransform(a: 1, b: 0, c: skewTan, d: 1, tx: 0, ty: 0))

            for (idx, letter) in LymmaLaunchTimeline.wordmarkLetters.enumerated() {
                let anim = state.wordmarkLetters[idx]
                guard anim.opacity > 0.001 else { continue }
                var letterCtx = wmCtx
                letterCtx.translateBy(x: CGFloat(letter.baseX), y: CGFloat(anim.offsetY))
                letterCtx.opacity = anim.opacity
                letterCtx.fill(
                    LymmaLaunchTimeline.buildPath(letter.cmds) { CGPoint(x: $0, y: $1) },
                    with: .color(LymmaColor.brandWordmark),
                    style: eo
                )
            }
        }
    }
}
