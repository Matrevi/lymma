import Foundation

/// 一帧 Apple Watch 设备运动数据（来自 CMDeviceMotion）。
public struct MotionSample: Hashable, Sendable {
    /// 相对会话开始的时间（秒）
    public var t: Double
    /// 姿态四元数
    public var attitude: Quat
    /// 陀螺仪角速度（rad/s，设备坐标系，已去偏）
    public var rotationRate: Vec3
    /// 用户加速度（g，设备坐标系，已去除重力）
    public var userAcceleration: Vec3
    /// 重力方向（g，设备坐标系）
    public var gravity: Vec3

    public init(t: Double, attitude: Quat, rotationRate: Vec3, userAcceleration: Vec3, gravity: Vec3) {
        self.t = t
        self.attitude = attitude
        self.rotationRate = rotationRate
        self.userAcceleration = userAcceleration
        self.gravity = gravity
    }
}

/// 紧凑二进制编码：每帧 8 字节时间 + 13 个 Float32 = 60 字节，整体再做 LZFSE 压缩。
public enum MotionSampleCodec {
    public static let recordSize = 8 + 13 * 4

    public static func append(_ s: MotionSample, to data: inout Data) {
        var t = s.t
        withUnsafeBytes(of: &t) { data.append(contentsOf: $0) }
        let f: [Float] = [
            Float(s.attitude.x), Float(s.attitude.y), Float(s.attitude.z), Float(s.attitude.w),
            Float(s.rotationRate.x), Float(s.rotationRate.y), Float(s.rotationRate.z),
            Float(s.userAcceleration.x), Float(s.userAcceleration.y), Float(s.userAcceleration.z),
            Float(s.gravity.x), Float(s.gravity.y), Float(s.gravity.z),
        ]
        f.withUnsafeBytes { data.append(contentsOf: $0) }
    }

    public static func encode(_ samples: [MotionSample]) -> Data {
        var d = Data()
        d.reserveCapacity(samples.count * recordSize)
        for s in samples { append(s, to: &d) }
        return d
    }

    public static func decode(_ data: Data) -> [MotionSample] {
        let n = data.count / recordSize
        var out = [MotionSample]()
        out.reserveCapacity(n)
        data.withUnsafeBytes { raw in
            for i in 0..<n {
                let base = i * recordSize
                let t = raw.loadUnaligned(fromByteOffset: base, as: Double.self)
                func f(_ k: Int) -> Double {
                    Double(raw.loadUnaligned(fromByteOffset: base + 8 + k * 4, as: Float.self))
                }
                out.append(MotionSample(
                    t: t,
                    attitude: Quat(x: f(0), y: f(1), z: f(2), w: f(3)),
                    rotationRate: Vec3(f(4), f(5), f(6)),
                    userAcceleration: Vec3(f(7), f(8), f(9)),
                    gravity: Vec3(f(10), f(11), f(12))
                ))
            }
        }
        return out
    }

    public static func compress(_ data: Data) throws -> Data {
        try (data as NSData).compressed(using: .lzfse) as Data
    }

    public static func decompress(_ data: Data) throws -> Data {
        try (data as NSData).decompressed(using: .lzfse) as Data
    }
}

/// 一次训练会话的元数据（手表端生成，随文件一起同步到 iPhone）。
public struct SessionMeta: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var startDate: Date
    public var endDate: Date
    public var sampleRate: Double
    public var sampleCount: Int
    public var activityName: String
    public var steps: Int
    public var distanceMeters: Double
    public var activeEnergyKcal: Double
    public var averageHeartRate: Double?
    public var maxHeartRate: Double?
    public var liveRepCount: Int
    /// 表冠是否朝向手掌一侧（决定前臂轴的正方向）
    public var crownTowardHand: Bool
    public var isHighRate: Bool
    public var isDemo: Bool
    /// 记录方式：健身（手部动作，默认原地）或跑步/步行（地图位移）。旧数据没有该字段，按健身处理。
    public var kind: SessionKind?
    public var resolvedKind: SessionKind { kind ?? .motion }
    /// 手表实际采集的采样率（文件里的数据可能已降采样到 `sampleRate`）。旧数据没有该字段。
    public var captureRate: Double?
    /// 扣除暂停后的有效时长（秒）。旧数据没有该字段。
    public var activeDuration: TimeInterval?
    /// 自动识别的完成组数，未经本人确认。旧数据没有该字段。
    public var setCount: Int?

    public init(
        id: UUID = UUID(), startDate: Date, endDate: Date, sampleRate: Double, sampleCount: Int,
        activityName: String, steps: Int = 0, distanceMeters: Double = 0, activeEnergyKcal: Double = 0,
        averageHeartRate: Double? = nil, maxHeartRate: Double? = nil, liveRepCount: Int = 0,
        crownTowardHand: Bool = true, isHighRate: Bool = false, isDemo: Bool = false, kind: SessionKind = .motion
    ) {
        self.id = id; self.startDate = startDate; self.endDate = endDate
        self.sampleRate = sampleRate; self.sampleCount = sampleCount; self.activityName = activityName
        self.steps = steps; self.distanceMeters = distanceMeters; self.activeEnergyKcal = activeEnergyKcal
        self.averageHeartRate = averageHeartRate; self.maxHeartRate = maxHeartRate
        self.liveRepCount = liveRepCount; self.crownTowardHand = crownTowardHand
        self.isHighRate = isHighRate; self.isDemo = isDemo; self.kind = kind
    }

    public var duration: TimeInterval { endDate.timeIntervalSince(startDate) }
}
