import Foundation

public let standardGravity = 9.80665

// MARK: - 坐标系对齐

public enum FrameAlignment {
    /// CoreMotion 四元数的方向约定在不同来源间可能相反。
    /// 用“重力在世界系中应为 (0,0,-1)”来判定：返回 true 表示 attitude 直接把设备系旋到世界系。
    public static func attitudeIsDeviceToWorld(_ samples: [MotionSample]) -> Bool {
        guard !samples.isEmpty else { return true }
        var direct = 0.0, conj = 0.0
        let step = max(1, samples.count / 500)
        for i in stride(from: 0, to: samples.count, by: step) {
            let s = samples[i]
            direct += s.attitude.rotate(s.gravity).z
            conj += s.attitude.conjugate.rotate(s.gravity).z
        }
        return direct <= conj
    }

    /// 设备系用户加速度 → 世界系（m/s²，z 竖直向上）。
    @inline(__always)
    public static func worldAcceleration(_ s: MotionSample, deviceToWorld: Bool) -> Vec3 {
        let q = deviceToWorld ? s.attitude : s.attitude.conjugate
        return q.rotate(s.userAcceleration) * standardGravity
    }
}

// MARK: - 手腕角度

public struct WristPose: Hashable, Sendable {
    /// 前臂抬起角（°）：前臂（手表 x 轴）相对水平面的仰角，手高于肘为正
    public var elevation: Double
    /// 腕部旋转（°）：绕前臂轴的旋前/旋后，表盘朝上为 0
    public var roll: Double
    /// 航向（°）：绕竖直轴的相对朝向
    public var heading: Double
}

public enum WristKinematics {
    public static func pose(_ s: MotionSample, crownTowardHand: Bool) -> WristPose {
        let g = s.gravity.normalized
        let sx = crownTowardHand ? 1.0 : -1.0
        let elevation = asin(max(-1, min(1, -g.x * sx))) * 180 / .pi
        let roll = atan2(g.y * sx, -g.z) * 180 / .pi
        return WristPose(elevation: elevation, roll: roll, heading: s.attitude.yaw * 180 / .pi)
    }
}

// MARK: - 组（Set）自动切分

public struct ActivitySegment: Codable, Hashable, Sendable {
    public var start: Int
    public var end: Int // 不含
}

public enum SetSegmenter {
    public struct Config: Sendable {
        public var onThreshold = 0.06      // g
        public var offThreshold = 0.03     // g
        public var window = 1.0            // s
        public var minSetDuration = 4.0    // s
        public var mergeGap = 2.5          // s
        public var gyroWeight = 0.05       // 每 rad/s 折算成多少 g
        public init() {}
    }

    /// 运动强度：用户加速度模长 + 角速度加权，单位 g。
    public static func energy(_ s: MotionSample, gyroWeight: Double) -> Double {
        let a = s.userAcceleration.length
        let w = s.rotationRate.length * gyroWeight
        return (a * a + w * w).squareRoot()
    }

    public static func segment(_ samples: [MotionSample], sampleRate fs: Double, config: Config = .init()) -> [ActivitySegment] {
        guard samples.count > 2 else { return [] }
        let e = samples.map { energy($0, gyroWeight: config.gyroWeight) }
        let rms = DSP.movingRMS(e, window: Int(config.window * fs))
        var raw: [ActivitySegment] = []
        var active = false
        var start = 0
        for i in 0..<rms.count {
            if !active, rms[i] > config.onThreshold { active = true; start = i }
            else if active, rms[i] < config.offThreshold { active = false; raw.append(.init(start: start, end: i)) }
        }
        if active { raw.append(.init(start: start, end: rms.count)) }

        var merged: [ActivitySegment] = []
        let gap = Int(config.mergeGap * fs)
        for seg in raw {
            if let last = merged.last, seg.start - last.end < gap {
                merged[merged.count - 1].end = seg.end
            } else {
                merged.append(seg)
            }
        }
        let minLen = Int(config.minSetDuration * fs)
        return merged.filter { $0.end - $0.start >= minLen }
    }
}

// MARK: - 动作次数（Rep）检测

public enum RepSignalKind: String, Codable, Sendable {
    case displacement = "手部位移"
    case elevation = "前臂角度"
    case roll = "腕部旋转"
}

public struct RepBoundary: Hashable, Sendable {
    public var start: Int
    public var peak: Int
    public var end: Int
}

public struct RepDetection: Sendable {
    public var kind: RepSignalKind
    public var period: Double // s
    public var periodicity: Double
    public var reps: [RepBoundary]
}

public enum RepDetector {
    /// candidates: 每个候选信号都是“位置型”（顶点=峰，底点=谷），已与整段会话对齐。
    public static func detect(candidates: [(RepSignalKind, [Double])], range: Range<Int>, fs: Double) -> RepDetection? {
        guard range.count > Int(fs) else { return nil }
        let decim = max(1, Int(fs / 25))
        let fsD = fs / Double(decim)

        var best: (kind: RepSignalKind, sig: [Double], lag: Int, score: Double)?
        for (kind, full) in candidates {
            let slice = Array(full[range])
            let m = DSP.mean(slice)
            let centered = slice.map { $0 - m }
            let ds = stride(from: 0, to: centered.count, by: decim).map { centered[$0] }
            let minLag = max(2, Int(0.5 * fsD))
            let maxLag = min(Int(8 * fsD), ds.count / 2)
            guard let ac = DSP.autocorrelationPeak(ds, minLag: minLag, maxLag: maxLag) else { continue }
            // 位移信号优先：同等周期性下略加分
            let score = ac.value + (kind == .displacement ? 0.05 : 0)
            if best == nil || score > best!.score {
                best = (kind, centered, ac.lag * decim, score)
            }
        }

        // 周期性弱（例如只做 1~2 次）时回退到位移信号 + 默认 2 秒周期
        let fallback: (RepSignalKind, [Double])? = candidates.first.map { ($0.0, Array($0.1[range])) }
        let kind: RepSignalKind
        let sig: [Double]
        let periodSamples: Int
        let periodicity: Double
        if let b = best, b.score > 0.35 {
            kind = b.kind; sig = b.sig; periodSamples = b.lag; periodicity = b.score
        } else if let f = fallback {
            let m = DSP.mean(f.1)
            kind = f.0; sig = f.1.map { $0 - m }; periodSamples = Int(2 * fs); periodicity = best?.score ?? 0
        } else {
            return nil
        }

        let p95 = DSP.percentile(sig, 0.95), p5 = DSP.percentile(sig, 0.05)
        let amp = p95 - p5
        guard amp > 1e-6 else { return nil }
        let peaks = DSP.findPeaks(sig, minDistance: max(1, Int(Double(periodSamples) * 0.55)),
                                  minProminence: amp * 0.3, maxSearch: periodSamples * 2)
        guard !peaks.isEmpty else { return RepDetection(kind: kind, period: Double(periodSamples) / fs, periodicity: periodicity, reps: []) }

        func argmin(_ lo: Int, _ hi: Int) -> Int {
            let a = max(0, lo), b = min(sig.count - 1, hi)
            guard a <= b else { return max(0, min(sig.count - 1, lo)) }
            var idx = a
            for i in a...b where sig[i] < sig[idx] { idx = i }
            return idx
        }

        var reps: [RepBoundary] = []
        for (k, p) in peaks.enumerated() {
            let lo = k > 0 ? peaks[k - 1] : p - periodSamples
            let hi = k + 1 < peaks.count ? peaks[k + 1] : p + periodSamples
            let s = argmin(lo, p), e = argmin(p, hi)
            guard e - s > Int(0.25 * fs) else { continue }
            reps.append(RepBoundary(start: range.lowerBound + s, peak: range.lowerBound + p, end: range.lowerBound + e))
        }
        return RepDetection(kind: kind, period: Double(periodSamples) / fs, periodicity: periodicity, reps: reps)
    }
}

// MARK: - 轨迹还原

public enum TrajectoryReconstructor {
    /// 对一次动作做双重积分。首尾施加零速约束（ZUPT），closeLoop 时再约束位置回到起点，
    /// 从而把积分漂移压到单次动作的时间尺度内。
    public static func reconstruct(worldAccel a: [Vec3], dt: Double, closeLoop: Bool = true) -> (position: [Vec3], velocity: [Vec3]) {
        guard a.count > 1 else { return (a.map { _ in .zero }, a.map { _ in .zero }) }
        func axis(_ comp: [Double]) -> ([Double], [Double]) {
            let v = DSP.pinEnds(DSP.cumtrapz(comp, dt: dt))
            var p = DSP.cumtrapz(v, dt: dt)
            if closeLoop { p = DSP.pinEnds(p) }
            return (p, v)
        }
        let (px, vx) = axis(a.map(\.x))
        let (py, vy) = axis(a.map(\.y))
        let (pz, vz) = axis(a.map(\.z))
        let pos = (0..<a.count).map { Vec3(px[$0], py[$0], pz[$0]) }
        let vel = (0..<a.count).map { Vec3(vx[$0], vy[$0], vz[$0]) }
        return (pos, vel)
    }
}

// MARK: - 姿态（欧拉角）

public struct AttitudeAngles: Hashable, Sendable {
    /// 横滚（绕 x，°）
    public var roll: Double
    /// 俯仰（绕 y，°）
    public var pitch: Double
    /// 偏航（绕竖直 z，°）
    public var yaw: Double
}

public extension FrameAlignment {
    /// 单帧判定四元数方向约定（实时场景用）。
    static func isDeviceToWorld(_ s: MotionSample) -> Bool {
        s.attitude.rotate(s.gravity).z <= s.attitude.conjugate.rotate(s.gravity).z
    }

    /// 设备在世界系中的姿态（ZYX 欧拉角，单位 °）。
    static func attitude(_ s: MotionSample, deviceToWorld: Bool) -> AttitudeAngles {
        let q = (deviceToWorld ? s.attitude : s.attitude.conjugate).normalized
        let r = atan2(2 * (q.w * q.x + q.y * q.z), 1 - 2 * (q.x * q.x + q.y * q.y))
        let p = asin(max(-1, min(1, 2 * (q.w * q.y - q.z * q.x))))
        let y = atan2(2 * (q.w * q.z + q.x * q.y), 1 - 2 * (q.y * q.y + q.z * q.z))
        let k = 180 / Double.pi
        return AttitudeAngles(roll: r * k, pitch: p * k, yaw: y * k)
    }
}
