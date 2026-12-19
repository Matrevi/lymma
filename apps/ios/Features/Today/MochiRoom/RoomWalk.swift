import Foundation

/// 在地面上量步长，撤销俯视相机对远近方向的压缩。过桌角时先走到过道。
struct RoomWalk {
    let points: [CGPoint]
    let lengths: [CGFloat]
    let duration: Double
    let startLift: CGFloat
    let endLift: CGFloat

    init(from start: CGPoint, lift: CGFloat, to target: RoomActivity) {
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
        duration = 0.28 + 2.05 * (distances.last ?? 0)
        startLift = lift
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

    func sample(time: Double) -> (ground: CGPoint, lift: CGFloat, pose: MochiFrame) {
        let t = min(1, max(0, time / duration))
        let length = lengths.last ?? 0
        let distance = length * (t * t * (3 - 2 * t))
        // 在桌角前后取对称采样。直线段保持原速，拐弯时沿小圆角过渡。
        let radius = min(0.045, distance, length - distance)
        let center = position(at: distance)
        let a = position(at: distance - radius), b = position(at: distance + radius)
        let p = CGPoint(x: (a.x + 2 * center.x + b.x) / 4, y: (a.y + 2 * center.y + b.y) / 4)
        let from = radius > 0 ? a : position(at: distance - 0.026)
        let to = radius > 0 ? b : position(at: distance + 0.026)
        let dx = to.x - from.x, dy = to.y - from.y
        let left = dx < 0, away = dy < 0
        let steps = max(1, (length / 0.24).rounded())
        let phase = sin(2 * .pi * steps * distance / max(0.001, length))
        let pose: MochiFrame
        if abs(dy) > abs(dx) * 0.37 {
            if abs(dx) < abs(dy) * 0.2 {
                pose = away ? .back : .front
            } else {
                pose = away ? (left ? .left135 : .right135) : (left ? .left45 : .right45)
            }
        } else if abs(phase) < 0.4 {
            pose = left ? .left : .right
        } else if phase > 0 {
            pose = left ? .stepLeft : .stepRight
        } else {
            pose = left ? .strideLeft : .strideRight
        }

        // 台阶高度与抬脚独立，接触影、遮挡和角色比例始终使用地面投影。
        let descend = max(0, 1 - t * 4)
        let ascend = max(0, 1 - (1 - t) * 4)
        let lift = startLift * descend + endLift * ascend + 0.009 * abs(phase)
        return (p, lift, pose)
    }
}
