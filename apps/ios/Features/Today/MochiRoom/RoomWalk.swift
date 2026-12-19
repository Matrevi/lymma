import Foundation

/// 在地面上量步长，撤销俯视相机对远近方向的压缩。过桌角时先走到过道。
struct RoomWalk {
    let points: [CGPoint]
    let lengths: [CGFloat]
    let duration: Double
    let startLift: CGFloat
    let endLift: CGFloat

    private let startPhase: CGFloat
    private let cycles: CGFloat

    init(from start: CGPoint, lift: CGFloat, to target: RoomActivity, phase: CGFloat = 0) {
        let end = target.anchor
        var route = [start]
        // 桌前沿挡住直接去床的路线。用同一个通道进出，途中改道也从当前位置接续。
        let front = CGPoint(x: 0.375, y: 0.856)
        let back = CGPoint(x: 0.372, y: RoomActivity.sleep.anchor.y)
        if start.x < front.x && start.y > 0.84 { route.append(front) }
        if start.x < back.x && start.y < 0.70 { route.append(back) }
        if target == .sleep { route.append(back) }
        if target == .game { route.append(front) }
        route.append(end)

        var stops = [start]
        var distances: [CGFloat] = [0]
        for point in route.dropFirst() {
            guard let last = stops.last else { break }
            let d = hypot(point.x - last.x, (point.y - last.y) / sin(30 * .pi / 180))
            guard d > 0.0001 else { continue }
            stops.append(point)
            distances.append((distances.last ?? 0) + d)
        }
        points = stops
        lengths = distances
        let length = distances.last ?? 0
        duration = 0.28 + 2.15 * length
        startPhase = phase
        // 全周期走两步，收步落在半周期边界。重定向时扣除上次已包含在离地高度中的抬脚量。
        let desired = max(phase == 0 ? 1 : 0.5, length / 0.235)
        cycles = ((phase + desired) * 2).rounded() / 2 - phase
        startLift = lift - Self.bob(phase)
        endLift = target.bedHeight
    }

    private func position(at distance: CGFloat) -> CGPoint {
        guard let index = lengths.indices.dropFirst().first(where: { lengths[$0] >= distance }) else {
            return points[points.count - 1]
        }
        let a = points[index - 1], b = points[index]
        let f = max(0, (distance - lengths[index - 1]) / (lengths[index] - lengths[index - 1]))
        return CGPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f)
    }

    private static func bob(_ phase: CGFloat) -> CGFloat {
        0.007 * abs(sin(2 * .pi * phase))
    }

    func sample(time: Double) -> (ground: CGPoint, lift: CGFloat, pose: MochiFrame, phase: CGFloat) {
        let t = min(1, max(0, time / duration))
        let length = lengths.last ?? 0
        // 起步与刹停各占 15%，中途匀速。用累计地面路程驱动步相，绕角不重新起步。
        let ramp = 0.15
        let fraction: Double
        if t < ramp { fraction = t * t / (2 * ramp) }
        else if t > 1 - ramp { fraction = 1 - ramp - (1 - t) * (1 - t) / (2 * ramp) }
        else { fraction = t - ramp / 2 }
        let progress = fraction / (1 - ramp)
        let distance = length * progress
        // 在桌角前后取对称采样。直线段保持原速，拐弯时沿小圆角过渡。
        let radius = min(0.045, distance, length - distance)
        let center = position(at: distance)
        let a = position(at: distance - radius), b = position(at: distance + radius)
        let p = CGPoint(x: (a.x + 2 * center.x + b.x) / 4, y: (a.y + 2 * center.y + b.y) / 4)
        let from = radius > 0 ? a : position(at: distance - 0.026)
        let to = radius > 0 ? b : position(at: distance + 0.026)
        let dx = to.x - from.x, dy = to.y - from.y
        // 朝向介于地面航向和屏幕投影之间，斜走到床边时仍能看到近侧的腿。
        let yaw = Float(atan2(dx, 1.5 * dy))
        let phase = startPhase + cycles * progress
        let pose = MochiFrame.walk(yaw: yaw, swing: sin(2 * .pi * phase))

        // 台阶高度与抬脚独立，接触影、遮挡和角色比例始终使用地面投影。
        func ease(_ time: Double) -> CGFloat {
            let u = min(1, max(0, time))
            return u * u * (3 - 2 * u)
        }
        let descend = 1 - ease(time / 0.26)
        let ascend = 1 - ease((duration - time) / 0.26)
        let lift = startLift * descend + endLift * ascend + Self.bob(phase)
        return (p, lift, pose, phase)
    }
}
