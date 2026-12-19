import Foundation

/// 实时状态快照（手表界面显示用）。
public struct LiveSnapshot: Hashable, Sendable {
    public var repCount = 0
    public var setCount = 0
    public var inSet = false
    public var repsInSet = 0           // 当前组已计次数（组外为 0）
    public var lastSetReps = 0         // 最近一个已结束组的次数
    public var restSeconds = 0.0       // 组间休息秒数（新组第一次计次或还没有完成过组时为 0）
    public var activity = 0.0          // g（滑动 RMS）
    public var elevation = 0.0         // °
    public var roll = 0.0              // °
    public var lastRepPeakAccel = 0.0  // m/s²
    public var lastRepPeakVelocity = 0.0 // m/s
    public var currentVelocity = 0.0   // m/s（主轴）
    public init() {}
}

/// 流式分析器：逐帧处理，O(1) 内存，适合在手表上跑。
/// 计次结果是实时预览，最终以 iPhone 上 `SessionAnalyzer` 的离线结果为准。
public final class LiveMotionAnalyzer {
    public private(set) var snapshot = LiveSnapshot()

    private let fs: Double
    private let dt: Double
    private let crownTowardHand: Bool

    // 坐标系判定
    private var frameVotes = 0
    private var frameDirect = 0.0, frameConj = 0.0
    private var deviceToWorld = true

    private var lpX: Biquad, lpY: Biquad, lpZ: Biquad
    private var filtersReady = false

    // 指数滑动协方差 + 增量幂迭代求主轴
    private var cov = [[0.0, 0.0, 0.0], [0.0, 0.0, 0.0], [0.0, 0.0, 0.002]]
    private var axis = Vec3(0, 0, 1)
    private let covAlpha: Double

    private var velocity = 0.0
    private var ampV = 0.0
    private var phaseUp: Bool?
    private var lastPhaseTime = -10.0
    private var halfCycles = 0
    private var t = 0.0

    private var energySq = 0.0
    private let energyAlpha: Double
    private var aboveFor = 0.0, belowFor = 0.0
    private var repsInCurrentSet = 0
    private var restStart: Double?     // 本次休息的起点（时间轴）
    private var setStartT = 0.0        // 当前组开始的时刻
    private var lastRepT = 0.0         // 最近一次计次的时刻
    /// 组内最后一次计次后超过这么久没有新的计次，视为这一组结束。
    static let noRepTimeout = 6.0
    /// 新组开始后超过这么久一次都没计到，视为误触发的空组。
    static let emptySetTimeout = 8.0
    private var repPeakAccel = 0.0
    private var repPeakVel = 0.0

    public init(sampleRate: Double, crownTowardHand: Bool = true) {
        fs = sampleRate
        dt = 1 / sampleRate
        self.crownTowardHand = crownTowardHand
        lpX = .lowPass(cutoff: 2, sampleRate: sampleRate)
        lpY = .lowPass(cutoff: 2, sampleRate: sampleRate)
        lpZ = .lowPass(cutoff: 2, sampleRate: sampleRate)
        covAlpha = 1 - exp(-1 / (4 * sampleRate))
        energyAlpha = 1 - exp(-1 / (0.7 * sampleRate))
    }

    /// 手动结束当前组时重置组内状态：立刻退出 `inSet` 并清空半周期与速度缓存，
    /// 避免点击「完成本组」后的放手动作被误计为新一组次数。不改动累计 `repCount` / `setCount`。
    public func endCurrentSet() {
        snapshot.inSet = false
        repsInCurrentSet = 0
        snapshot.repsInSet = 0
        belowFor = 0
        aboveFor = 0
        phaseUp = nil
        halfCycles = 0
        velocity = 0
        ampV = 0
        repPeakAccel = 0
        repPeakVel = 0
    }

    /// 训练结束时调用：收尾进行中的组。
    public func finish() {
        if snapshot.inSet, repsInCurrentSet > 0 { snapshot.setCount += 1 }
        snapshot.inSet = false
        if repsInCurrentSet > 0 { snapshot.lastSetReps = repsInCurrentSet }
        repsInCurrentSet = 0
        snapshot.repsInSet = 0
        snapshot.restSeconds = 0
        restStart = nil
    }

    /// 处理一帧。返回 true 表示刚刚计了一次。
    @discardableResult
    public func process(_ s: MotionSample) -> Bool {
        t += dt

        if frameVotes < 25 {
            frameDirect += s.attitude.rotate(s.gravity).z
            frameConj += s.attitude.conjugate.rotate(s.gravity).z
            frameVotes += 1
            deviceToWorld = frameDirect <= frameConj
        }

        let a = FrameAlignment.worldAcceleration(s, deviceToWorld: deviceToWorld)
        if !filtersReady {
            lpX.reset(to: a.x); lpY.reset(to: a.y); lpZ.reset(to: a.z)
            filtersReady = true
        }
        let f = Vec3(lpX.process(a.x), lpY.process(a.y), lpZ.process(a.z))

        // 姿态
        let pose = WristKinematics.pose(s, crownTowardHand: crownTowardHand)
        snapshot.elevation = pose.elevation
        snapshot.roll = pose.roll

        // 运动强度 + 组切分（滞回）
        let e = SetSegmenter.energy(s, gyroWeight: 0.05)
        energySq += energyAlpha * (e * e - energySq)
        let rms = energySq.squareRoot()
        snapshot.activity = rms
        if snapshot.inSet {
            belowFor = rms < 0.03 ? belowFor + dt : 0
            let quiet = belowFor > 2.5
            let stalled = repsInCurrentSet > 0
                ? t - lastRepT > Self.noRepTimeout
                : t - setStartT > Self.emptySetTimeout
            if quiet || stalled {
                snapshot.inSet = false
                if repsInCurrentSet > 0 {
                    snapshot.setCount += 1
                    snapshot.lastSetReps = repsInCurrentSet
                    // 休息起点：安静结束的回溯到低强度开始时；超时结束的回溯到最后一次计次
                    restStart = quiet ? t - belowFor : lastRepT
                }
                repsInCurrentSet = 0
                snapshot.repsInSet = 0
                phaseUp = nil
                halfCycles = 0
            }
        } else {
            aboveFor = rms > 0.06 ? aboveFor + dt : 0
            if aboveFor > 0.5 {
                // 新组开始，但休息计时要等第一次动作被计到才清零（误触发的空组不打断休息）
                snapshot.inSet = true; belowFor = 0; repsInCurrentSet = 0; halfCycles = 0; phaseUp = nil
                snapshot.repsInSet = 0
                setStartT = t
                aboveFor = 0
            }
        }
        if let restStart { snapshot.restSeconds = max(0, t - restStart) }

        // 主轴
        let arr = [f.x, f.y, f.z]
        for i in 0..<3 { for j in 0..<3 { cov[i][j] += covAlpha * (arr[i] * arr[j] - cov[i][j]) } }
        var next = Vec3(
            cov[0][0] * axis.x + cov[0][1] * axis.y + cov[0][2] * axis.z,
            cov[1][0] * axis.x + cov[1][1] * axis.y + cov[1][2] * axis.z,
            cov[2][0] * axis.x + cov[2][1] * axis.y + cov[2][2] * axis.z
        ).normalized
        if next != .zero {
            if next.dot(axis) < 0 { next = -next }
            axis = next
        }

        // 主轴速度（泄漏积分 = 高通，抑制漂移）
        let sAx = f.dot(axis)
        velocity = velocity * (1 - dt / 1.2) + sAx * dt
        snapshot.currentVelocity = velocity
        ampV = max(ampV * (1 - dt / 3), abs(velocity))
        repPeakAccel = max(repPeakAccel, f.length)
        repPeakVel = max(repPeakVel, abs(velocity))

        guard snapshot.inSet, ampV > 0.08 else { return false }
        // 按“半周期”计数：每两个半周期（上+下，顺序不限）记一次。
        // 这样不论先向心还是先离心都正确，且动作停止时多出的半个周期会被自然舍去。
        let th = 0.35 * ampV
        var newPhase: Bool?
        if velocity > th, phaseUp != true { newPhase = true }
        else if velocity < -th, phaseUp != false { newPhase = false }
        guard let up = newPhase, t - lastPhaseTime > 0.25 else { return false }
        phaseUp = up
        lastPhaseTime = t
        halfCycles += 1
        var counted = false
        if halfCycles % 2 == 0 {
            snapshot.repCount += 1
            repsInCurrentSet += 1
            snapshot.repsInSet = repsInCurrentSet
            lastRepT = t
            if repsInCurrentSet == 1 { restStart = nil; snapshot.restSeconds = 0 }
            snapshot.lastRepPeakAccel = repPeakAccel
            snapshot.lastRepPeakVelocity = repPeakVel
            repPeakAccel = 0
            repPeakVel = 0
            counted = true
        }
        return counted
    }
}
