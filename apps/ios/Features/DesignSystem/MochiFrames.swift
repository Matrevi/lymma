import SwiftUI

/// 角度以鼻尖朝向屏幕右侧为正。方向帧逐张绘制，发缝和胸口闪电不能翻转。
enum MochiFrame: String, CaseIterable {
    case front, right45, right, right135, back, left135, left, left45
    case lift, wave, waveOut = "wave-out"
    case stretch, sleep, game, esports, skip, jump, lower, curl
    case stepLeft = "step-l", strideLeft = "stride-l"
    case stepRight = "step-r", strideRight = "stride-r"

    case stepFront = "step-front", strideFront = "stride-front"
    case stepBack = "step-back", strideBack = "stride-back"
    case stepLeft45 = "step-l45", strideLeft45 = "stride-l45"
    case stepLeft135 = "step-l135", strideLeft135 = "stride-l135"
    case stepRight45 = "step-r45", strideRight45 = "stride-r45"
    case stepRight135 = "step-r135", strideRight135 = "stride-r135"

    /// 以每 45° 为一组，转身与行走复用同一朝向。两侧触地之间穿插收腿帧。
    static let gait: [(facing: Self, step: Self, stride: Self)] = [
        (.front, .stepFront, .strideFront), (.right45, .stepRight45, .strideRight45),
        (.right, .stepRight, .strideRight), (.right135, .stepRight135, .strideRight135),
        (.back, .stepBack, .strideBack), (.left135, .stepLeft135, .strideLeft135),
        (.left, .stepLeft, .strideLeft), (.left45, .stepLeft45, .strideLeft45)
    ]
    static let directions = gait.map(\.facing)
    static let greeting: [Self] = [.lift, .wave, .waveOut]
    static let interval = Float.pi / 4
    var name: String { "lymma-mochi-" + rawValue }

    func picture(load: (MochiFrame) -> UIImage?) -> UIImage? {
        if let image = load(self) { return image }
        if self == .esports, let rear = load(.back) { return rear }
        if let pair = Self.gait.first(where: { $0.step == self || $0.stride == self }),
           let standing = load(pair.facing) { return standing }
        return load(.front)
    }

    private static func directionIndex(_ yaw: Float) -> Int {
        guard yaw.isFinite else { return 0 }
        let index = Int((yaw.remainder(dividingBy: 2 * .pi) / interval).rounded())
        return (index + directions.count) % directions.count
    }

    static func view(_ yaw: Float) -> Self {
        directions[directionIndex(yaw)]
    }

    static func walk(yaw: Float, swing: CGFloat) -> Self {
        let frames = gait[directionIndex(yaw)]
        if abs(swing) < 0.34 { return frames.facing }
        return swing > 0 ? frames.step : frames.stride
    }

    var direction: String {
        switch self {
        case .left45: "左前方"
        case .left: "左侧面"
        case .left135: "左后方"
        case .back: "背面"
        case .right135: "右后方"
        case .right: "右侧面"
        case .right45: "右前方"
        default: "正面"
        }
    }

    static func pose(yaw: Float, elapsed: Double?, reduced: Bool) -> Self {
        let turn = view(yaw)
        guard turn == .front, let elapsed, (0..<3.7).contains(elapsed) else { return turn }
        if reduced { return .wave }
        switch elapsed {
        case ..<0.14: return .front
        case ..<0.38, 3.46...: return .lift
        case 0.75..<1.04, 1.29..<1.58, 1.84..<2.11, 2.65..<2.93: return .waveOut
        default: return .wave
        }
    }
}

enum MochiExpression: String, CaseIterable {
    case blink, small, medium, wide
    var name: String { "lymma-mochi-" + rawValue }

    static func mouth(open: Double) -> Self? {
        guard open.isFinite, open > 0.10 else { return nil }
        if open < 0.36 { return .small }
        return open < 0.70 ? .medium : .wide
    }
}

struct MochiFrames {
    let canTurn: Bool
    let canGreet: Bool

    init(available: (MochiFrame) -> Bool) {
        canTurn = MochiFrame.directions.allSatisfy(available)
        canGreet = canTurn && MochiFrame.greeting.allSatisfy(available)
    }

    @MainActor static let bundled = Self { UIImage(named: $0.name) != nil }
}

/// 主帧不做形变。表情是独立的眼、口小图，沿正面图相同的中心线和眉弓定位。
struct MochiPicture: View {
    let frame: MochiFrame
    var expression: MochiExpression?

    var body: some View {
        if let image = frame.picture(load: { UIImage(named: $0.name) }) {
            Image(uiImage: image).resizable().interpolation(.high)
                .overlay {
                    if let expression, let face = UIImage(named: expression.name) {
                        GeometryReader { proxy in
                            let h = proxy.size.height
                            let eyes = expression == .blink
                            Image(uiImage: face).resizable().interpolation(.high)
                                .aspectRatio(contentMode: .fit)
                                .frame(width: h * (eyes ? 0.285 : 0.159))
                                .mask {
                                    RoundedRectangle(cornerRadius: h * 0.027)
                                        .padding(h * 0.006).blur(radius: h * 0.006)
                                }
                                .position(x: proxy.size.width * 0.5, y: h * (eyes ? 0.281 : 0.391))
                        }
                    }
                }
                .aspectRatio(image.size.width / image.size.height, contentMode: .fit)
        } else {
            Text("墨驰").font(.headline)
        }
    }
}
