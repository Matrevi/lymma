import Foundation

extension RoomActivity {
    /// 统一为地面坐标，躺下时床面高度单独投影。
    var bedHeight: CGFloat { self == .sleep ? 0.153 : 0 }

    var anchor: CGPoint {
        switch self {
        case .sleep: CGPoint(x: 0.251, y: 0.674)
        case .game: CGPoint(x: 0.326, y: 0.913)
        case .window: CGPoint(x: 0.410, y: 0.646)
        case .weights: CGPoint(x: 0.513, y: 0.819)
        case .mat, .skip, .stretch: CGPoint(x: 0.479, y: 0.819)
        }
    }

    func pose(time: Double, still: Bool) -> MochiFrame? {
        switch self {
        case .mat: nil
        case .sleep: .sleep
        case .window: .left135
        case .game: .esports
        case .skip: !still && RopeCycle(time: time).airborne ? .jump : .skip
        case .weights: !still && cos(time * 2.54) < 0 ? .curl : .lower
        case .stretch: .stretch
        }
    }
}

/// 以一圈绳为周期。脚在下半圈离地，过脚时达到最高点。数值按人物图高归一化。
struct RopeCycle {
    static let period: Double = 0.72
    private let phase: CGFloat

    init(time: Double) {
        phase = time.truncatingRemainder(dividingBy: Self.period) / Self.period
    }

    var lift: CGFloat { 0.112 * max(0, 1 - pow((phase - 0.5) / 0.285, 2)) }
    var airborne: Bool { lift > 0.015 }
    var inFront: Bool { phase < 0.5 }
    var arc: CGFloat {
        let projection = -cos(2 * .pi * phase)
        return projection * (projection < 0 ? 0.713 : 0.428)
    }
}
