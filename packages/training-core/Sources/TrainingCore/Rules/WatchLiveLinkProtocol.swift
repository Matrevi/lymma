import Foundation

// MARK: - 3D Geometry Primitives (Wire-compatible with Watch LiveLink v1 / MotionKit)

/// 三维向量（双精度，与 Watch LiveLink v1 / MotionKit 坐标系一致）。
public struct WatchVec3: Codable, Hashable, Sendable {
    public var x: Double
    public var y: Double
    public var z: Double

    public init(_ x: Double, _ y: Double, _ z: Double) {
        self.x = x
        self.y = y
        self.z = z
    }

    public static let zero = WatchVec3(0, 0, 0)

    public var length: Double { (x * x + y * y + z * z).squareRoot() }

    public var normalized: WatchVec3 {
        let len = length
        return len > 1e-12 ? self / len : .zero
    }

    public func dot(_ other: WatchVec3) -> Double {
        x * other.x + y * other.y + z * other.z
    }

    public func cross(_ other: WatchVec3) -> WatchVec3 {
        WatchVec3(
            y * other.z - z * other.y,
            z * other.x - x * other.z,
            x * other.y - y * other.x
        )
    }

    public static func + (lhs: WatchVec3, rhs: WatchVec3) -> WatchVec3 {
        WatchVec3(lhs.x + rhs.x, lhs.y + rhs.y, lhs.z + rhs.z)
    }

    public static func - (lhs: WatchVec3, rhs: WatchVec3) -> WatchVec3 {
        WatchVec3(lhs.x - rhs.x, lhs.y - rhs.y, lhs.z - rhs.z)
    }

    public static func * (lhs: WatchVec3, scalar: Double) -> WatchVec3 {
        WatchVec3(lhs.x * scalar, lhs.y * scalar, lhs.z * scalar)
    }

    public static func * (scalar: Double, rhs: WatchVec3) -> WatchVec3 {
        rhs * scalar
    }

    public static func / (lhs: WatchVec3, scalar: Double) -> WatchVec3 {
        WatchVec3(lhs.x / scalar, lhs.y / scalar, lhs.z / scalar)
    }

    public static prefix func - (value: WatchVec3) -> WatchVec3 {
        WatchVec3(-value.x, -value.y, -value.z)
    }
}

/// 单位四元数（用于 CMDeviceMotion.attitude 旋转计算）。
public struct WatchQuat: Codable, Hashable, Sendable {
    public var x: Double
    public var y: Double
    public var z: Double
    public var w: Double

    public init(x: Double, y: Double, z: Double, w: Double) {
        self.x = x
        self.y = y
        self.z = z
        self.w = w
    }

    public static let identity = WatchQuat(x: 0, y: 0, z: 0, w: 1)

    public var conjugate: WatchQuat {
        WatchQuat(x: -x, y: -y, z: -z, w: w)
    }

    public var normalized: WatchQuat {
        let norm = (x * x + y * y + z * z + w * w).squareRoot()
        guard norm > 1e-12 else { return .identity }
        return WatchQuat(x: x / norm, y: y / norm, z: z / norm, w: w / norm)
    }

    public func rotate(_ vector: WatchVec3) -> WatchVec3 {
        let u = WatchVec3(x, y, z)
        let t = u.cross(vector) * 2
        return vector + t * w + u.cross(t)
    }

    /// 绕竖直轴的航向角（弧度）。
    public var yaw: Double {
        atan2(2 * (w * z + x * y), 1 - 2 * (y * y + z * z))
    }
}

/// 设备在世界系中的欧拉角（ZYX，单位 °）。
public struct WatchAttitudeAngles: Codable, Hashable, Sendable {
    public var roll: Double
    public var pitch: Double
    public var yaw: Double

    public init(roll: Double, pitch: Double, yaw: Double) {
        self.roll = roll
        self.pitch = pitch
        self.yaw = yaw
    }
}

/// 手腕在世界系下的相对姿态（前臂仰角、腕部旋转与航向，单位 °）。
public struct WatchWristPose: Codable, Hashable, Sendable {
    public var elevation: Double
    public var roll: Double
    public var heading: Double

    public init(elevation: Double, roll: Double, heading: Double) {
        self.elevation = elevation
        self.roll = roll
        self.heading = heading
    }
}

// MARK: - Session Kind, MotionSample & SessionMeta

/// Watch 训练的记录方式（`motion` 健身动作 / `route` 跑步路线）。
public enum WatchSessionKind: String, Codable, Sendable, CaseIterable {
    case motion
    case route

    public var title: String {
        self == .motion ? "健身" : "跑步 / 步行"
    }
}

/// 一帧 Apple Watch 运动传感器数据（60 字节紧凑二进制编码，与 Watch `MotionSample` 字节级兼容）。
public struct WatchMotionSample: Hashable, Sendable {
    /// 相对训练开始的时间（秒）
    public var t: Double
    /// 姿态四元数
    public var attitude: WatchQuat
    /// 陀螺仪角速度（rad/s，设备坐标系）
    public var rotationRate: WatchVec3
    /// 用户加速度（g，设备坐标系，已去除重力）
    public var userAcceleration: WatchVec3
    /// 重力方向（g，设备坐标系）
    public var gravity: WatchVec3

    public init(
        t: Double,
        attitude: WatchQuat,
        rotationRate: WatchVec3,
        userAcceleration: WatchVec3,
        gravity: WatchVec3
    ) {
        self.t = t
        self.attitude = attitude
        self.rotationRate = rotationRate
        self.userAcceleration = userAcceleration
        self.gravity = gravity
    }
}

/// 60 字节小端帧编解码 + Apple LZFSE 压缩/解压（与 Watch `.lsms` / `LSC1` 完全一致）。
public enum WatchMotionSampleCodec {
    public static let recordSize = 8 + 13 * 4 // 60 bytes

    public static func append(_ sample: WatchMotionSample, to data: inout Data) {
        var bits = sample.t.bitPattern.littleEndian
        withUnsafeBytes(of: &bits) { data.append(contentsOf: $0) }
        let floats: [Float] = [
            Float(sample.attitude.x), Float(sample.attitude.y), Float(sample.attitude.z), Float(sample.attitude.w),
            Float(sample.rotationRate.x), Float(sample.rotationRate.y), Float(sample.rotationRate.z),
            Float(sample.userAcceleration.x), Float(sample.userAcceleration.y), Float(sample.userAcceleration.z),
            Float(sample.gravity.x), Float(sample.gravity.y), Float(sample.gravity.z),
        ]
        for value in floats {
            var le = value.bitPattern.littleEndian
            withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
        }
    }

    public static func encode(_ samples: [WatchMotionSample]) -> Data {
        var out = Data()
        out.reserveCapacity(samples.count * recordSize)
        for sample in samples {
            append(sample, to: &out)
        }
        return out
    }

    public static func decode(_ data: Data) -> [WatchMotionSample] {
        let count = data.count / recordSize
        guard count > 0, data.count.isMultiple(of: recordSize) else { return [] }
        var out: [WatchMotionSample] = []
        out.reserveCapacity(count)

        let valid = data.withUnsafeBytes { raw -> Bool in
            for i in 0..<count {
                let base = i * recordSize
                let tBits = UInt64(littleEndian: raw.loadUnaligned(fromByteOffset: base, as: UInt64.self))
                let t = Double(bitPattern: tBits)

                func floatAt(_ index: Int) -> Double {
                    let fBits = UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: base + 8 + index * 4, as: UInt32.self))
                    return Double(Float(bitPattern: fBits))
                }

                guard t.isFinite, (0..<13).allSatisfy({ floatAt($0).isFinite }) else { return false }
                out.append(WatchMotionSample(
                    t: t,
                    attitude: WatchQuat(x: floatAt(0), y: floatAt(1), z: floatAt(2), w: floatAt(3)),
                    rotationRate: WatchVec3(floatAt(4), floatAt(5), floatAt(6)),
                    userAcceleration: WatchVec3(floatAt(7), floatAt(8), floatAt(9)),
                    gravity: WatchVec3(floatAt(10), floatAt(11), floatAt(12))
                ))
            }
            return true
        }
        return valid ? out : []
    }

    public static func compress(_ data: Data) throws -> Data {
        #if os(iOS) || os(macOS) || os(watchOS) || os(tvOS) || os(visionOS)
        return try (data as NSData).compressed(using: .lzfse) as Data
        #else
        throw TrainingFailure.unavailable
        #endif
    }

    public static func decompress(_ data: Data) throws -> Data {
        #if os(iOS) || os(macOS) || os(watchOS) || os(tvOS) || os(visionOS)
        return try (data as NSData).decompressed(using: .lzfse) as Data
        #else
        throw TrainingFailure.unavailable
        #endif
    }
}

/// 一次手表训练的元数据（JSON，ISO8601 日期，与 Watch `SessionMeta` 字段名完全一致）。
public struct WatchSessionMeta: Codable, Hashable, Sendable, Identifiable {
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
    public var crownTowardHand: Bool
    public var isHighRate: Bool
    public var isDemo: Bool
    /// 旧数据可能缺少此字段，使用 `resolvedKind` 默认按 `.motion` 处理。
    public var kind: WatchSessionKind?
    /// 手表原始采集采样率（如 200 Hz），旧数据可能缺失。
    public var captureRate: Double?
    /// 扣除暂停后的有效时长（秒）。旧数据缺失时用 `duration`。
    public var activeDuration: TimeInterval?
    /// 手表自动识别的完成组数，未经本人确认。旧数据缺失。
    public var setCount: Int?

    public var resolvedKind: WatchSessionKind { kind ?? .motion }
    public var duration: TimeInterval { max(0, endDate.timeIntervalSince(startDate)) }
    /// 汇总用时长：优先有效时长，且不超过开始到结束的跨度。
    public var trainingDuration: TimeInterval {
        guard let activeDuration, activeDuration.isFinite, activeDuration >= 0 else { return duration }
        return min(activeDuration, duration)
    }

    public init(
        id: UUID = UUID(),
        startDate: Date,
        endDate: Date,
        sampleRate: Double,
        sampleCount: Int,
        activityName: String,
        steps: Int = 0,
        distanceMeters: Double = 0,
        activeEnergyKcal: Double = 0,
        averageHeartRate: Double? = nil,
        maxHeartRate: Double? = nil,
        liveRepCount: Int = 0,
        crownTowardHand: Bool = true,
        isHighRate: Bool = false,
        isDemo: Bool = false,
        kind: WatchSessionKind? = .motion,
        captureRate: Double? = nil,
        activeDuration: TimeInterval? = nil,
        setCount: Int? = nil
    ) {
        self.id = id
        self.startDate = startDate
        self.endDate = endDate
        self.sampleRate = sampleRate
        self.sampleCount = sampleCount
        self.activityName = activityName
        self.steps = steps
        self.distanceMeters = distanceMeters
        self.activeEnergyKcal = activeEnergyKcal
        self.averageHeartRate = averageHeartRate
        self.maxHeartRate = maxHeartRate
        self.liveRepCount = liveRepCount
        self.crownTowardHand = crownTowardHand
        self.isHighRate = isHighRate
        self.isDemo = isDemo
        self.kind = kind
        self.activeDuration = activeDuration
        self.setCount = setCount
        self.captureRate = captureRate
    }
}

public extension JSONEncoder {
    /// 与 Watch LiveLink v1 一致的 ISO8601 JSON 编码器。
    static var watchLiveLink: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }
}

public extension JSONDecoder {
    /// 与 Watch LiveLink v1 一致的 ISO8601 JSON 解码器。
    static var watchLiveLink: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

// MARK: - Route Models & Analyzer

/// GPS 路线点（与 Watch `RoutePoint` JSON 字段完全一致）。
public struct WatchRoutePoint: Codable, Hashable, Sendable {
    public var t: Double
    public var lat: Double
    public var lon: Double
    public var alt: Double
    public var hAcc: Double
    public var speed: Double
    public var course: Double

    public init(
        t: Double,
        lat: Double,
        lon: Double,
        alt: Double,
        hAcc: Double,
        speed: Double,
        course: Double
    ) {
        self.t = t
        self.lat = lat
        self.lon = lon
        self.alt = alt
        self.hAcc = hAcc
        self.speed = speed
        self.course = course
    }
}

/// 每公里分段统计。
public struct WatchRouteSplit: Codable, Hashable, Sendable, Identifiable {
    public var index: Int
    public var meters: Double
    public var seconds: Double
    public var pace: Double { meters > 1 ? seconds / meters * 1000 : 0 }
    public var id: Int { index }

    public init(index: Int, meters: Double, seconds: Double) {
        self.index = index
        self.meters = meters
        self.seconds = seconds
    }
}

/// 跑步路线汇总（距离、移动时长、配速、海拔变化、公里分段）。
public struct WatchRouteSummary: Codable, Hashable, Sendable {
    public var distance: Double
    public var movingTime: Double
    public var totalTime: Double
    public var averagePace: Double
    public var bestSplitPace: Double
    public var maxSpeed: Double
    public var elevationGain: Double
    public var elevationLoss: Double
    public var splits: [WatchRouteSplit]
    public var validPoints: Int
    public var totalPoints: Int

    public init(
        distance: Double = 0,
        movingTime: Double = 0,
        totalTime: Double = 0,
        averagePace: Double = 0,
        bestSplitPace: Double = 0,
        maxSpeed: Double = 0,
        elevationGain: Double = 0,
        elevationLoss: Double = 0,
        splits: [WatchRouteSplit] = [],
        validPoints: Int = 0,
        totalPoints: Int = 0
    ) {
        self.distance = distance
        self.movingTime = movingTime
        self.totalTime = totalTime
        self.averagePace = averagePace
        self.bestSplitPace = bestSplitPace
        self.maxSpeed = maxSpeed
        self.elevationGain = elevationGain
        self.elevationLoss = elevationLoss
        self.splits = splits
        self.validPoints = validPoints
        self.totalPoints = totalPoints
    }
}

public enum WatchRouteAnalyzer {
    /// 水平精度差于 30 m 的点不参与距离与配速统计。
    public static let maxHorizontalAccuracy = 30.0

    public static func haversine(_ a: WatchRoutePoint, _ b: WatchRoutePoint) -> Double {
        let earthRadius = 6_371_000.0
        let rad = Double.pi / 180.0
        let dLat = (b.lat - a.lat) * rad
        let dLon = (b.lon - a.lon) * rad
        let sinLat = sin(dLat / 2)
        let sinLon = sin(dLon / 2)
        let h = sinLat * sinLat + cos(a.lat * rad) * cos(b.lat * rad) * sinLon * sinLon
        return 2 * earthRadius * asin(min(1, h.squareRoot()))
    }

    /// 过滤精度并按 `t` 升序去重（应对 `lsRoute` 失败重发产生的重复点）。
    public static func deduplicatedValid(_ points: [WatchRoutePoint]) -> [WatchRoutePoint] {
        let sorted = points
            .filter { $0.hAcc >= 0 && $0.hAcc <= maxHorizontalAccuracy && $0.t.isFinite }
            .sorted { $0.t < $1.t }
        var unique: [WatchRoutePoint] = []
        unique.reserveCapacity(sorted.count)
        for pt in sorted {
            if let last = unique.last, abs(last.t - pt.t) < 1e-6 {
                // 保留精度更高的一条
                if pt.hAcc < last.hAcc {
                    unique[unique.count - 1] = pt
                }
            } else {
                unique.append(pt)
            }
        }
        return unique
    }

    public static func summarize(_ points: [WatchRoutePoint]) -> WatchRouteSummary {
        var summary = WatchRouteSummary()
        summary.totalPoints = points.count
        let valid = deduplicatedValid(points)
        summary.validPoints = valid.count
        guard valid.count >= 2 else { return summary }
        summary.totalTime = valid.last!.t - valid.first!.t

        var splitStartT = valid[0].t
        var splitMeters = 0.0
        var altRef = valid[0].alt

        for i in 1..<valid.count {
            let d = haversine(valid[i - 1], valid[i])
            let dt = valid[i].t - valid[i - 1].t
            guard dt > 0 else { continue }
            let speed = d / dt
            guard speed < 12.0 else { continue } // 过滤 GPS 跳点

            summary.distance += d
            if speed > 0.5 { summary.movingTime += dt }
            summary.maxSpeed = max(summary.maxSpeed, valid[i].speed >= 0 ? valid[i].speed : speed)

            let dz = valid[i].alt - altRef
            if dz > 3.0 {
                summary.elevationGain += dz
                altRef = valid[i].alt
            } else if dz < -3.0 {
                summary.elevationLoss -= dz
                altRef = valid[i].alt
            }

            splitMeters += d
            while splitMeters >= 1000.0 {
                let over = splitMeters - 1000.0
                let tAtKm = valid[i].t - (d > 0 ? over / d * dt : 0)
                summary.splits.append(WatchRouteSplit(
                    index: summary.splits.count + 1,
                    meters: 1000.0,
                    seconds: tAtKm - splitStartT
                ))
                splitStartT = tAtKm
                splitMeters = over
            }
        }

        if splitMeters > 50.0 {
            summary.splits.append(WatchRouteSplit(
                index: summary.splits.count + 1,
                meters: splitMeters,
                seconds: valid.last!.t - splitStartT
            ))
        }

        summary.averagePace = summary.distance > 10.0 ? summary.movingTime / summary.distance * 1000.0 : 0
        summary.bestSplitPace = summary.splits.filter { $0.meters >= 1000.0 }.map(\.pace).min() ?? 0
        return summary
    }

    public static func recentPace(_ points: [WatchRoutePoint], window: Double = 20.0) -> Double {
        let valid = deduplicatedValid(points)
        guard let last = valid.last else { return 0 }
        let recent = valid.filter { last.t - $0.t <= window }
        guard recent.count >= 2 else { return 0 }
        var d = 0.0
        for i in 1..<recent.count {
            let step = haversine(recent[i - 1], recent[i])
            let dt = recent[i].t - recent[i - 1].t
            if dt > 0, step / dt < 12.0 {
                d += step
            }
        }
        let dt = recent.last!.t - recent.first!.t
        return d > 5.0 && dt > 0 ? dt / d * 1000.0 : 0
    }

    public static func formatPace(_ secPerKm: Double) -> String {
        guard secPerKm > 0, secPerKm.isFinite, secPerKm < 3600 else { return "--'--\"" }
        let totalSeconds = Int(secPerKm.rounded())
        return String(format: "%d'%02d\"", totalSeconds / 60, totalSeconds % 60)
    }
}

// MARK: - LiveLink v1 Protocol Codec

/// Apple Watch ↔ iPhone LiveLink v1 协议编解码器（与 `apps/watchos/docs/watch-api/README.md` 100% 兼容）。
public enum WatchLiveLink {
    public static let version = 1
    public static let streamRate = 15.0
    public static let fileRate = 15.0

    public static let runTargetKey = "runTargetMeters"
    public static let maxRunTargetMeters = 100_000.0

    /// 二进制数据块魔数 "LSC1" (`4C 53 43 31`)
    static let chunkMagic: [UInt8] = [0x4C, 0x53, 0x43, 0x31]
    static let chunkHeaderSize = 4 + 16 + 4 + 4 // 28 bytes

    public struct Chunk: Hashable, Sendable {
        public var session: UUID
        public var seq: UInt32
        public var firstIndex: UInt32
        public var samples: [WatchMotionSample]

        public init(session: UUID, seq: UInt32, firstIndex: UInt32, samples: [WatchMotionSample]) {
            self.session = session
            self.seq = seq
            self.firstIndex = firstIndex
            self.samples = samples
        }
    }

    public struct Start: Hashable, Sendable {
        public var id: UUID
        public var kind: WatchSessionKind
        public var title: String
        public var startDate: Date
        public var sampleRate: Double
        public var crownTowardHand: Bool

        public init(
            id: UUID,
            kind: WatchSessionKind,
            title: String,
            startDate: Date,
            sampleRate: Double,
            crownTowardHand: Bool
        ) {
            self.id = id
            self.kind = kind
            self.title = title
            self.startDate = startDate
            self.sampleRate = sampleRate
            self.crownTowardHand = crownTowardHand
        }
    }

    public struct Stats: Codable, Hashable, Sendable {
        public var elapsed: Double
        public var heartRate: Double
        public var steps: Int
        public var distance: Double
        public var cadence: Double
        public var energy: Double
        public var reps: Int
        public var sets: Int
        public var inSet: Bool

        public init(
            elapsed: Double = 0,
            heartRate: Double = 0,
            steps: Int = 0,
            distance: Double = 0,
            cadence: Double = 0,
            energy: Double = 0,
            reps: Int = 0,
            sets: Int = 0,
            inSet: Bool = false
        ) {
            self.elapsed = elapsed
            self.heartRate = heartRate
            self.steps = steps
            self.distance = distance
            self.cadence = cadence
            self.energy = energy
            self.reps = reps
            self.sets = sets
            self.inSet = inSet
        }
    }

    public enum Event: Hashable, Sendable {
        case start(Start)
        case stats(UUID, Stats)
        case route(UUID, [WatchRoutePoint])
        case end(WatchSessionMeta)
    }

    public enum Command: String, Codable, Sendable, CaseIterable {
        case status
        case pause
        case resume
        case end
    }

    public struct WatchStatus: Codable, Hashable, Sendable {
        public enum State: String, Codable, Sendable {
            case idle, starting, running, paused, finishing, summary
        }

        public var ok: Bool
        public var state: State
        public var session: UUID?
        public var kind: WatchSessionKind?
        public var title: String?
        public var elapsed: Double
        public var error: String?

        public init(
            ok: Bool,
            state: State,
            session: UUID? = nil,
            kind: WatchSessionKind? = nil,
            title: String? = nil,
            elapsed: Double = 0,
            error: String? = nil
        ) {
            self.ok = ok
            self.state = state
            self.session = session
            self.kind = kind
            self.title = title
            self.elapsed = elapsed
            self.error = error
        }

        public var message: [String: Any] {
            var dict: [String: Any] = [
                "kind": "lsStatus",
                "v": WatchLiveLink.version,
                "ok": ok,
                "state": state.rawValue,
                "elapsed": elapsed,
            ]
            if let session { dict["id"] = session.uuidString }
            if let kind { dict["type"] = kind.rawValue }
            if let title { dict["title"] = title }
            if let error { dict["error"] = error }
            return dict
        }

        public init?(message: [String: Any]) {
            guard message["kind"] as? String == "lsStatus",
                  let rawState = message["state"] as? String,
                  let state = State(rawValue: rawState) else {
                return nil
            }
            self.init(
                ok: WatchLiveLink.boolValue(message["ok"]) ?? false,
                state: state,
                session: (message["id"] as? String).flatMap(UUID.init(uuidString:)),
                kind: (message["type"] as? String).flatMap(WatchSessionKind.init(rawValue:)),
                title: message["title"] as? String,
                elapsed: WatchLiveLink.doubleValue(message["elapsed"]) ?? 0,
                error: message["error"] as? String
            )
        }
    }

    // MARK: Binary Chunk Codec ("LSC1")

    public static func encodeChunk(
        session: UUID,
        seq: UInt32,
        firstIndex: UInt32,
        samples: [WatchMotionSample]
    ) -> Data? {
        guard let compressed = try? WatchMotionSampleCodec.compress(WatchMotionSampleCodec.encode(samples)) else {
            return nil
        }
        var data = Data(chunkMagic)
        withUnsafeBytes(of: session.uuid) { data.append(contentsOf: $0) }
        var seqLE = seq.littleEndian
        withUnsafeBytes(of: &seqLE) { data.append(contentsOf: $0) }
        var firstLE = firstIndex.littleEndian
        withUnsafeBytes(of: &firstLE) { data.append(contentsOf: $0) }
        data.append(compressed)
        return data
    }

    public static func decodeChunk(_ data: Data) -> Chunk? {
        guard data.count > chunkHeaderSize, Array(data.prefix(4)) == chunkMagic else {
            return nil
        }
        let header = [UInt8](data.prefix(chunkHeaderSize))
        let uuid = UUID(uuid: (
            header[4], header[5], header[6], header[7],
            header[8], header[9], header[10], header[11],
            header[12], header[13], header[14], header[15],
            header[16], header[17], header[18], header[19]
        ))
        func u32(_ offset: Int) -> UInt32 {
            UInt32(header[offset])
                | (UInt32(header[offset + 1]) << 8)
                | (UInt32(header[offset + 2]) << 16)
                | (UInt32(header[offset + 3]) << 24)
        }
        guard let raw = try? WatchMotionSampleCodec.decompress(Data(data.dropFirst(chunkHeaderSize))) else {
            return nil
        }
        let samples = WatchMotionSampleCodec.decode(raw)
        guard !samples.isEmpty else { return nil }
        return Chunk(
            session: uuid,
            seq: u32(20),
            firstIndex: u32(24),
            samples: samples
        )
    }

    // MARK: Dictionary Message Codec

    public static func message(_ event: Event) -> [String: Any] {
        var dict: [String: Any]
        switch event {
        case .start(let start):
            dict = [
                "kind": "lsStart",
                "id": start.id.uuidString,
                "type": start.kind.rawValue,
                "title": start.title,
                "start": start.startDate.timeIntervalSince1970,
                "fs": start.sampleRate,
                "crown": start.crownTowardHand,
            ]
        case .stats(let id, let stats):
            dict = [
                "kind": "lsStat",
                "id": id.uuidString,
                "el": stats.elapsed,
                "hr": stats.heartRate,
                "steps": stats.steps,
                "dist": stats.distance,
                "cad": stats.cadence,
                "kcal": stats.energy,
                "reps": stats.reps,
                "sets": stats.sets,
                "inSet": stats.inSet,
            ]
        case .route(let id, let points):
            dict = [
                "kind": "lsRoute",
                "id": id.uuidString,
                "pts": (try? JSONEncoder().encode(points)) ?? Data(),
            ]
        case .end(let meta):
            dict = [
                "kind": "lsEnd",
                "meta": (try? JSONEncoder.watchLiveLink.encode(meta)) ?? Data(),
            ]
        }
        dict["v"] = version
        return dict
    }

    public static func parse(_ message: [String: Any]) -> Event? {
        if let v = intValue(message["v"]), v != version {
            return nil
        }
        guard let kind = message["kind"] as? String else { return nil }
        switch kind {
        case "lsStart":
            guard let idString = message["id"] as? String,
                  let id = UUID(uuidString: idString) else {
                return nil
            }
            let sessionKind = (message["type"] as? String).flatMap(WatchSessionKind.init(rawValue:)) ?? .motion
            let title = message["title"] as? String ?? "训练"
            let startEpoch = doubleValue(message["start"]) ?? Date().timeIntervalSince1970
            let sampleRate = doubleValue(message["fs"]) ?? (sessionKind == .motion ? streamRate : 0)
            let crown = boolValue(message["crown"]) ?? true
            return .start(Start(
                id: id,
                kind: sessionKind,
                title: title,
                startDate: Date(timeIntervalSince1970: startEpoch),
                sampleRate: sampleRate,
                crownTowardHand: crown
            ))

        case "lsStat":
            guard let idString = message["id"] as? String,
                  let id = UUID(uuidString: idString) else {
                return nil
            }
            let stats = Stats(
                elapsed: doubleValue(message["el"]) ?? 0,
                heartRate: doubleValue(message["hr"]) ?? 0,
                steps: intValue(message["steps"]) ?? 0,
                distance: doubleValue(message["dist"]) ?? 0,
                cadence: doubleValue(message["cad"]) ?? 0,
                energy: doubleValue(message["kcal"]) ?? 0,
                reps: intValue(message["reps"]) ?? 0,
                sets: intValue(message["sets"]) ?? 0,
                inSet: boolValue(message["inSet"]) ?? false
            )
            return .stats(id, stats)

        case "lsRoute":
            guard let idString = message["id"] as? String,
                  let id = UUID(uuidString: idString),
                  let data = message["pts"] as? Data,
                  let points = try? JSONDecoder().decode([WatchRoutePoint].self, from: data) else {
                return nil
            }
            return .route(id, points)

        case "lsEnd":
            guard let data = message["meta"] as? Data,
                  let meta = try? JSONDecoder.watchLiveLink.decode(WatchSessionMeta.self, from: data) else {
                return nil
            }
            return .end(meta)

        default:
            return nil
        }
    }

    public static func message(_ command: Command, session: UUID? = nil) -> [String: Any] {
        var payload: [String: Any] = ["kind": "lsCmd", "v": version, "cmd": command.rawValue]
        if command == .end, let session { payload["id"] = session.uuidString }
        return payload
    }

    public static func parseCommand(_ message: [String: Any]) -> Command? {
        guard message["kind"] as? String == "lsCmd",
              let raw = message["cmd"] as? String else {
            return nil
        }
        return Command(rawValue: raw)
    }

    /// 构造 iPhone → Watch 的跑步目标距离 applicationContext（`meters == 0` 表示清除目标）。
    public static func runTargetContext(meters: Double) -> [String: Any] {
        let sanitized: Double
        if meters.isFinite, meters > 0, meters <= maxRunTargetMeters {
            sanitized = meters
        } else {
            sanitized = 0
        }
        return ["v": version, "kind": "lsRunTarget", runTargetKey: sanitized]
    }

    public static func parseRunTarget(_ context: [String: Any]) -> Double? {
        guard let raw = context[runTargetKey] else { return nil }
        guard let meters = doubleValue(raw), meters.isFinite, meters > 0, meters <= maxRunTargetMeters else {
            return 0
        }
        return meters
    }

    // MARK: Safe Plist Value Converters

    static func doubleValue(_ value: Any?) -> Double? {
        if let d = value as? Double { return d }
        if let i = value as? Int { return Double(i) }
        if let f = value as? Float { return Double(f) }
        if let n = value as? NSNumber { return n.doubleValue }
        return nil
    }

    static func intValue(_ value: Any?) -> Int? {
        if let i = value as? Int { return i }
        if let d = value as? Double { return Int(d) }
        if let n = value as? NSNumber { return n.intValue }
        return nil
    }

    static func boolValue(_ value: Any?) -> Bool? {
        if let b = value as? Bool { return b }
        if let n = value as? NSNumber { return n.boolValue }
        return nil
    }
}

// MARK: - Legacy Optional "live" Debug Summary Packet

/// 手表自检页（10 Hz）及训练中（2 Hz）发送的可选摘要包（`kind == "live"`）。
public struct WatchLivePacket: Hashable, Sendable {
    public var mode: String
    public var t: Double
    public var rate: Double
    public var attitude: WatchAttitudeAngles
    public var gyro: WatchVec3
    public var acc: WatchVec3
    public var gravity: WatchVec3
    public var elevation: Double
    public var wristRoll: Double
    public var velocity: Double
    public var reps: Int
    public var sets: Int
    public var inSet: Bool
    public var lastPeakAccel: Double
    public var steps: Int
    public var distance: Double
    public var heartRate: Double

    public init(
        mode: String = "diag",
        t: Double = 0,
        rate: Double = 0,
        attitude: WatchAttitudeAngles = WatchAttitudeAngles(roll: 0, pitch: 0, yaw: 0),
        gyro: WatchVec3 = .zero,
        acc: WatchVec3 = .zero,
        gravity: WatchVec3 = .zero,
        elevation: Double = 0,
        wristRoll: Double = 0,
        velocity: Double = 0,
        reps: Int = 0,
        sets: Int = 0,
        inSet: Bool = false,
        lastPeakAccel: Double = 0,
        steps: Int = 0,
        distance: Double = 0,
        heartRate: Double = 0
    ) {
        self.mode = mode
        self.t = t
        self.rate = rate
        self.attitude = attitude
        self.gyro = gyro
        self.acc = acc
        self.gravity = gravity
        self.elevation = elevation
        self.wristRoll = wristRoll
        self.velocity = velocity
        self.reps = reps
        self.sets = sets
        self.inSet = inSet
        self.lastPeakAccel = lastPeakAccel
        self.steps = steps
        self.distance = distance
        self.heartRate = heartRate
    }

    public init?(message: [String: Any]) {
        guard message["kind"] as? String == "live" else { return nil }
        func vec3(_ key: String) -> WatchVec3 {
            if let arr = message[key] as? [Double], arr.count >= 3 {
                return WatchVec3(arr[0], arr[1], arr[2])
            }
            if let arr = message[key] as? [NSNumber], arr.count >= 3 {
                return WatchVec3(arr[0].doubleValue, arr[1].doubleValue, arr[2].doubleValue)
            }
            return .zero
        }
        let attVec = vec3("att")
        self.init(
            mode: message["mode"] as? String ?? "diag",
            t: WatchLiveLink.doubleValue(message["t"]) ?? 0,
            rate: WatchLiveLink.doubleValue(message["rate"]) ?? 0,
            attitude: WatchAttitudeAngles(roll: attVec.x, pitch: attVec.y, yaw: attVec.z),
            gyro: vec3("gyro"),
            acc: vec3("acc"),
            gravity: vec3("grav"),
            elevation: WatchLiveLink.doubleValue(message["elev"]) ?? 0,
            wristRoll: WatchLiveLink.doubleValue(message["wroll"]) ?? 0,
            velocity: WatchLiveLink.doubleValue(message["vel"]) ?? 0,
            reps: WatchLiveLink.intValue(message["reps"]) ?? 0,
            sets: WatchLiveLink.intValue(message["sets"]) ?? 0,
            inSet: WatchLiveLink.boolValue(message["inSet"]) ?? false,
            lastPeakAccel: WatchLiveLink.doubleValue(message["peak"]) ?? 0,
            steps: WatchLiveLink.intValue(message["steps"]) ?? 0,
            distance: WatchLiveLink.doubleValue(message["dist"]) ?? 0,
            heartRate: WatchLiveLink.doubleValue(message["hr"]) ?? 0
        )
    }

    public var message: [String: Any] {
        [
            "kind": "live",
            "mode": mode,
            "t": t,
            "rate": rate,
            "att": [attitude.roll, attitude.pitch, attitude.yaw],
            "gyro": [gyro.x, gyro.y, gyro.z],
            "acc": [acc.x, acc.y, acc.z],
            "grav": [gravity.x, gravity.y, gravity.z],
            "elev": elevation,
            "wroll": wristRoll,
            "vel": velocity,
            "reps": reps,
            "sets": sets,
            "inSet": inSet,
            "peak": lastPeakAccel,
            "steps": steps,
            "dist": distance,
            "hr": heartRate,
        ]
    }
}

// MARK: - Wrist Kinematics & Bridge to DumbbellRepEngine

/// 从 Watch 传感器帧提取手腕角度并桥接为 `TrainingCore.WristPoseSample`。
public enum WatchWristKinematics {
    public static func pose(_ sample: WatchMotionSample, crownTowardHand: Bool) -> WatchWristPose {
        let g = sample.gravity.normalized
        let sx = crownTowardHand ? 1.0 : -1.0
        let elevation = asin(max(-1.0, min(1.0, -g.x * sx))) * 180.0 / .pi
        let roll = atan2(g.y * sx, -g.z) * 180.0 / .pi
        return WatchWristPose(elevation: elevation, roll: roll, heading: sample.attitude.yaw * 180.0 / .pi)
    }

    /// 归一化两个角度的最短有符号差值至 `[-180, 180]` 度。
    public static func shortestAngleDeltaDegrees(from baseline: Double, to current: Double) -> Double {
        var delta = (current - baseline).truncatingRemainder(dividingBy: 360.0)
        if delta > 180.0 { delta -= 360.0 }
        if delta < -180.0 { delta += 360.0 }
        return delta
    }

    /// 将 Watch 实时帧相对中立基线的姿态偏差转换为 `DumbbellRepEngine` 可消费的 `WristPoseSample`。
    /// - Parameters:
    ///   - side: 用户明确设置的腕表佩戴侧（`.left` 或 `.right`）；若未知则由调用方跳过，绝不猜测。
    ///   - baseline: 组开始/校准时的腕部中立姿态。
    ///   - current: 当前时刻腕部姿态。
    ///   - concentricVelocityMPS: 可选经标定的实时向心速度（正值有效，非正传 `nil`）。
    public static func makeWristMotionSample(
        side: WorkingSide,
        baseline: WatchWristPose,
        current: WatchWristPose,
        concentricVelocityMPS: Double? = nil
    ) -> WristPoseSample {
        let flexionDelta = abs(shortestAngleDeltaDegrees(from: baseline.elevation, to: current.elevation))
        let twistDelta = shortestAngleDeltaDegrees(from: baseline.roll, to: current.roll)
        let validVelocity: Double?
        if let v = concentricVelocityMPS, v.isFinite, v > 0 {
            validVelocity = v
        } else {
            validVelocity = nil
        }
        return WristPoseSample(
            side: side,
            flexionDegrees: flexionDelta,
            twistDegrees: twistDelta,
            concentricVelocityMPS: validVelocity
        )
    }
}
