import CoreMotion
import SwiftUI

/// 手机竖屏。Core Motion 的 Y 轴朝上，绘图坐标的 Y 轴朝下。
struct CupLevel {
    private(set) var angle: Double = 0

    static func shouldTrack(onHome: Bool, visible: Bool, active: Bool, reduceMotion: Bool, hasWater: Bool) -> Bool {
        onHome && visible && active && !reduceMotion && hasWater
    }

    static func direction(x: Double, y: Double) -> Double {
        // 平放时重力几乎垂直屏幕，投影角度不稳定。
        guard x.isFinite, y.isFinite, hypot(x, y) >= 0.15 else { return 0 }
        return atan2(-x, -y)
    }

    mutating func update(x: Double, y: Double) {
        let target = Self.direction(x: x, y: y)
        let difference = target - angle
        let turn = atan2(sin(difference), cos(difference))
        if abs(turn) > 0.005 {
            angle += turn * 0.48
        } else if target == 0 {
            angle = 0
        }
    }

    /// 沿重力方向移动水面，使矩形绘制区的填充比例在旋转后不变。
    static func offset(size: CGSize, angle: Double, fraction: Double) -> CGFloat {
        let x = size.width * abs(sin(angle)), y = size.height * abs(cos(angle))
        let long = max(x, y), short = min(x, y)
        let part = max(0, min(fraction, 1 - fraction))
        // 水面靠近角点时切出三角形，经过两条对边后面积随位移线性变化。
        let distance = 2 * part * long < short
            ? (long + short) * 0.5 - sqrt(2 * part * short * long)
            : long * (0.5 - part)
        return fraction > 0.5 ? -distance : distance
    }
}

struct HomeWaterGlass: View {
    let onHome: Bool
    let amount: Int
    let plan: HydrationPlan
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var visible = false
    @State private var angle = 0.0

    var body: some View {
        let enabled = CupLevel.shouldTrack(onHome: onHome, visible: visible, active: phase == .active,
                                           reduceMotion: reduceMotion, hasWater: amount < plan.goal)
        WaterGlass(amount: amount, plan: plan, tilt: enabled ? angle : 0)
            .onScrollVisibilityChange(threshold: 0.1) { visible = $0 }
            .task(id: enabled) {
                guard enabled else { return }
                await CupMotion.shared.follow { angle = $0 }
            }
    }
}

@MainActor private final class CupMotion {
    static let shared = CupMotion()
    private let motion = CMMotionManager()
    private var session = 0

    func follow(_ display: (Double) -> Void) async {
        guard motion.isDeviceMotionAvailable, !Task.isCancelled else { return }
        session += 1
        let current = session
        var level = CupLevel()
        var previousTime: TimeInterval?
        var missed = 0
        motion.deviceMotionUpdateInterval = 1.0 / 25
        motion.startDeviceMotionUpdates()
        defer {
            // 切换标签后，旧任务的清理不能中断新任务。
            if session == current {
                motion.stopDeviceMotionUpdates()
                display(0)
            }
        }
        while session == current && !Task.isCancelled {
            do { try await Task.sleep(for: .milliseconds(40)) } catch { break }
            guard session == current, !Task.isCancelled else { break }
            guard let sample = motion.deviceMotion, sample.timestamp != previousTime else {
                missed += 1
                if missed >= 25 { break }
                continue
            }
            #if DEBUG
            if previousTime == nil { print("Lymma: home cup received device motion") }
            #endif
            missed = 0
            previousTime = sample.timestamp
            let last = level.angle
            level.update(x: sample.gravity.x, y: sample.gravity.y)
            if level.angle != last { display(level.angle) }
        }
    }
}
