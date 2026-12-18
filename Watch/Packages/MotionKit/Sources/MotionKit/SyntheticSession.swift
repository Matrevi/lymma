import Foundation

/// 合成训练数据：用于没有真机时的演示和单元测试。
/// 模拟“前臂上抬 + 手部上下往复”的力量动作，逐次轻微变慢以模拟疲劳。
public enum SyntheticSession {
    public static func make(
        sets: Int = 3, repsPerSet: Int = 8, sampleRate fs: Double = 100,
        amplitude: Double = 0.45, period: Double = 2.0, rest: Double = 12,
        noise: Double = 0.004, seed: UInt64 = 42
    ) -> [MotionSample] {
        var rng = SplitMix(seed: seed)
        var out: [MotionSample] = []
        var t = 0.0
        let dt = 1 / fs
        let theta0 = -20.0 * .pi / 180
        let dTheta = 70.0 * .pi / 180

        func emit(aWorld: Vec3, theta: Double, thetaDot: Double) {
            // 绕 y 轴旋转 -θ：设备 x 轴（前臂）抬起 θ
            let q = Quat.axisAngle(Vec3(0, 1, 0), -theta)
            let inv = q.conjugate
            let g = inv.rotate(Vec3(0, 0, -1))
            let ua = inv.rotate(aWorld) / standardGravity
            out.append(MotionSample(
                t: t, attitude: q,
                rotationRate: Vec3(rng.gauss() * 0.01, -thetaDot + rng.gauss() * 0.01, rng.gauss() * 0.01),
                userAcceleration: Vec3(ua.x + rng.gauss() * noise, ua.y + rng.gauss() * noise, ua.z + rng.gauss() * noise),
                gravity: g
            ))
            t += dt
        }

        func restFor(_ seconds: Double) {
            for _ in 0..<Int(seconds * fs) { emit(aWorld: .zero, theta: theta0, thetaDot: 0) }
        }

        restFor(4)
        for s in 0..<sets {
            for k in 0..<repsPerSet {
                let p = period * (1 + 0.04 * Double(k)) * (1 + 0.05 * Double(s))
                let w = 2 * Double.pi / p
                let steps = Int(p * fs)
                for i in 0..<steps {
                    let ph = w * Double(i) * dt
                    // 位置：z = A(1-cosφ)/2，x = 0.05(1-cosφ)/2，y = 0.03 sinφ（形成小椭圆环）
                    let az = amplitude / 2 * w * w * cos(ph)
                    let ax = 0.05 / 2 * w * w * cos(ph)
                    let ay = -0.03 * w * w * sin(ph)
                    let theta = theta0 + dTheta * (1 - cos(ph)) / 2
                    let thetaDot = dTheta / 2 * w * sin(ph)
                    emit(aWorld: Vec3(ax, ay, az), theta: theta, thetaDot: thetaDot)
                }
            }
            restFor(s == sets - 1 ? 4 : rest)
        }
        return out
    }

    public static func makeMeta(samples: [MotionSample], sampleRate: Double = 100, start: Date = Date()) -> SessionMeta {
        let duration = samples.last?.t ?? 0
        return SessionMeta(
            startDate: start.addingTimeInterval(-duration), endDate: start,
            sampleRate: sampleRate, sampleCount: samples.count, activityName: "演示 · 力量训练",
            steps: 42, distanceMeters: 31, activeEnergyKcal: 18, averageHeartRate: 118, maxHeartRate: 146,
            liveRepCount: 0, crownTowardHand: true, isHighRate: false, isDemo: true
        )
    }
}

struct SplitMix {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    mutating func uniform() -> Double { Double(next() >> 11) / Double(1 << 53) }
    mutating func gauss() -> Double {
        let u1 = max(uniform(), 1e-12), u2 = uniform()
        return (-2 * log(u1)).squareRoot() * cos(2 * .pi * u2)
    }
}
