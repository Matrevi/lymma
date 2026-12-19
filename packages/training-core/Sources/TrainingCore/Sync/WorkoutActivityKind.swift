import Foundation

/// Apple Watch 与 iPhone 共享的训练活动类型。
/// 仅 `.walking` 与 `.running` 允许采集定位与路线；`.strength` 严禁将手腕摆动计作有氧距离。
public enum WorkoutActivityKind: String, Codable, Sendable, Equatable, CaseIterable {
    case strength
    case walking
    case running

    public var displayName: String {
        switch self {
        case .strength:
            return "力量训练"
        case .walking:
            return "步行"
        case .running:
            return "跑步"
        }
    }

    public var isCardio: Bool {
        switch self {
        case .strength:
            return false
        case .walking, .running:
            return true
        }
    }

    public var activityIdentifier: String {
        switch self {
        case .strength:
            return "traditionalStrengthTraining"
        case .walking:
            return "walking"
        case .running:
            return "running"
        }
    }

    internal var lwr1ActivityCode: UInt8? {
        switch self {
        case .strength:
            return nil
        case .walking:
            return 1
        case .running:
            return 2
        }
    }

    internal init?(lwr1ActivityCode: UInt8) {
        switch lwr1ActivityCode {
        case 1:
            self = .walking
        case 2:
            self = .running
        default:
            return nil
        }
    }
}

/// 步行/跑步有氧会话实时汇总指标。缺测值保留 `nil`，展示为 `"—"`，绝不填零。
public struct CardioMetrics: Codable, Sendable, Equatable {
    public static let minPlausiblePaceSecondsPerKm: Double = 60.0
    public static let maxPlausiblePaceSecondsPerKm: Double = 3600.0

    public let distanceMeters: Double?
    public let paceSecondsPerKm: Double?
    public let stepCount: Int?
    public let cadenceStepsPerMinute: Double?
    public let gpsPointCount: Int
    public let isLocationAvailable: Bool

    public static let empty = CardioMetrics(
        distanceMeters: nil,
        paceSecondsPerKm: nil,
        stepCount: nil,
        cadenceStepsPerMinute: nil,
        gpsPointCount: 0,
        isLocationAvailable: false
    )

    public init(
        distanceMeters: Double? = nil,
        paceSecondsPerKm: Double? = nil,
        stepCount: Int? = nil,
        cadenceStepsPerMinute: Double? = nil,
        gpsPointCount: Int = 0,
        isLocationAvailable: Bool = false
    ) {
        self.distanceMeters = distanceMeters
        self.paceSecondsPerKm = paceSecondsPerKm
        self.stepCount = stepCount
        self.cadenceStepsPerMinute = cadenceStepsPerMinute
        self.gpsPointCount = max(0, gpsPointCount)
        self.isLocationAvailable = isLocationAvailable
    }

    /// 由有效距离与时长计算配速（秒/公里）：`(activeSeconds / distanceMeters) * 1000`。
    /// 暂停、质量不足、零距离、非有限或超出合理区间 `[60, 3600]` 秒/公里时返回 `nil`。
    public static func paceSecondsPerKm(
        distanceMeters: Double,
        activeSeconds: Double,
        isPaused: Bool,
        qualityValid: Bool
    ) -> Double? {
        guard !isPaused,
              qualityValid,
              distanceMeters.isFinite,
              activeSeconds.isFinite,
              distanceMeters > 0,
              activeSeconds > 0 else {
            return nil
        }
        let pace = (activeSeconds / distanceMeters) * 1000.0
        guard pace.isFinite,
              pace >= minPlausiblePaceSecondsPerKm,
              pace <= maxPlausiblePaceSecondsPerKm else {
            return nil
        }
        return pace
    }

    /// 距离格式化为两位小数公里（如 `"1.25"`），缺测或负值返回 `"—"`。
    public var formattedDistanceKm: String {
        guard let distanceMeters, distanceMeters.isFinite, distanceMeters >= 0 else {
            return "—"
        }
        return String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), distanceMeters / 1000.0)
    }

    /// 配速格式化为 `"M'SS\""`（如 `"5'30\""`），缺测或越界返回 `"—"`。
    public var formattedPaceMinPerKm: String {
        guard let paceSecondsPerKm,
              paceSecondsPerKm.isFinite,
              paceSecondsPerKm >= Self.minPlausiblePaceSecondsPerKm,
              paceSecondsPerKm <= Self.maxPlausiblePaceSecondsPerKm else {
            return "—"
        }
        let totalSeconds = Int(paceSecondsPerKm.rounded())
        let minutes = totalSeconds / 60
        let seconds = totalSeconds % 60
        return String(format: "%d'%02d\"", locale: Locale(identifier: "en_US_POSIX"), minutes, seconds)
    }
}

/// 单条室外步行/跑步定位轨迹点。
public struct RouteTrackPoint: Codable, Sendable, Equatable {
    public let elapsedSeconds: Double
    public let latitude: Double
    public let longitude: Double
    public let altitudeMeters: Double
    public let horizontalAccuracyMeters: Double
    public let speedMetersPerSecond: Double

    public init(
        elapsedSeconds: Double,
        latitude: Double,
        longitude: Double,
        altitudeMeters: Double = 0,
        horizontalAccuracyMeters: Double,
        speedMetersPerSecond: Double = -1
    ) {
        self.elapsedSeconds = elapsedSeconds
        self.latitude = latitude
        self.longitude = longitude
        self.altitudeMeters = altitudeMeters
        self.horizontalAccuracyMeters = horizontalAccuracyMeters
        self.speedMetersPerSecond = speedMetersPerSecond
    }

    internal var isCoordinateValid: Bool {
        latitude.isFinite
            && (-90.0...90.0).contains(latitude)
            && longitude.isFinite
            && (-180.0...180.0).contains(longitude)
    }

    internal var isValidForWireEncoding: Bool {
        isCoordinateValid
            && elapsedSeconds.isFinite && elapsedSeconds >= 0 && Float(elapsedSeconds).isFinite
            && altitudeMeters.isFinite && Float(altitudeMeters).isFinite
            && horizontalAccuracyMeters.isFinite && Float(horizontalAccuracyMeters).isFinite
            && speedMetersPerSecond.isFinite && Float(speedMetersPerSecond).isFinite
    }
}

/// 解码后的 `LWR1` 路线轨迹载荷。
public struct DecodedRouteTrack: Sendable, Equatable {
    public let sessionID: UUID
    public let activityKind: WorkoutActivityKind
    public let points: [RouteTrackPoint]

    public init(sessionID: UUID, activityKind: WorkoutActivityKind, points: [RouteTrackPoint]) {
        self.sessionID = sessionID
        self.activityKind = activityKind
        self.points = points
    }
}

/// `LWR1` 紧凑路线二进制 + `Foundation` `LZFSE` 压缩编解码器。
///
/// 线缆格式：
/// - `[0..3]` ASCII 魔数 `"LWR1"`
/// - `[4..19]` 16 B UUID `sessionID`
/// - `[20..23]` `UInt32` LE `pointCount`
/// - `[24]` `UInt8` 活动码（`1 = walking`, `2 = running`）
/// - `[25..27]` 3 B 保留零位
/// - `[28..]` `LZFSE` 压缩后的内层点阵（未压缩精确 `pointCount × 36 B`）
public enum RouteTrackCodec {
    public static let magic: [UInt8] = [0x4C, 0x57, 0x52, 0x31] // "LWR1"
    public static let headerByteCount = 28
    public static let pointByteCount = 36
    public static let maxPointCount = 1_000_000

    public static func encode(
        sessionID: UUID,
        activityKind: WorkoutActivityKind,
        points: [RouteTrackPoint]
    ) throws -> Data {
        guard let activityCode = activityKind.lwr1ActivityCode,
              points.count <= maxPointCount,
              let countUInt32 = UInt32(exactly: points.count) else {
            throw TrainingFailure.invalidInput
        }

        var rawPayload = [UInt8](repeating: 0, count: points.count * pointByteCount)
        for (index, point) in points.enumerated() {
            guard point.isValidForWireEncoding else {
                throw TrainingFailure.invalidInput
            }
            let base = index * pointByteCount
            writeDoubleLE(point.latitude, into: &rawPayload, at: base)
            writeDoubleLE(point.longitude, into: &rawPayload, at: base + 8)
            writeFloatLE(Float(point.elapsedSeconds), into: &rawPayload, at: base + 16)
            writeFloatLE(Float(point.altitudeMeters), into: &rawPayload, at: base + 20)
            writeFloatLE(Float(point.horizontalAccuracyMeters), into: &rawPayload, at: base + 24)
            writeFloatLE(Float(point.speedMetersPerSecond), into: &rawPayload, at: base + 28)
            writeUInt32LE(0, into: &rawPayload, at: base + 32)
        }

        let compressed: Data
        do {
            compressed = try (Data(rawPayload) as NSData).compressed(using: .lzfse) as Data
        } catch {
            throw TrainingFailure.invalidInput
        }

        var header = [UInt8](repeating: 0, count: headerByteCount)
        header[0] = magic[0]
        header[1] = magic[1]
        header[2] = magic[2]
        header[3] = magic[3]

        let uuidBytes = sessionID.uuid
        withUnsafeBytes(of: uuidBytes) { raw in
            for idx in 0..<16 {
                header[4 + idx] = raw[idx]
            }
        }

        writeUInt32LE(countUInt32, into: &header, at: 20)
        header[24] = activityCode
        header[25] = 0
        header[26] = 0
        header[27] = 0

        var wire = Data(capacity: headerByteCount + compressed.count)
        wire.append(contentsOf: header)
        wire.append(compressed)
        return wire
    }

    public static func decode(_ data: Data) throws -> DecodedRouteTrack {
        guard data.count >= headerByteCount else {
            throw TrainingFailure.invalidInput
        }
        let headerBytes = [UInt8](data.prefix(headerByteCount))
        guard headerBytes[0] == magic[0],
              headerBytes[1] == magic[1],
              headerBytes[2] == magic[2],
              headerBytes[3] == magic[3],
              headerBytes[25] == 0,
              headerBytes[26] == 0,
              headerBytes[27] == 0 else {
            throw TrainingFailure.invalidInput
        }

        guard let activityKind = WorkoutActivityKind(lwr1ActivityCode: headerBytes[24]) else {
            throw TrainingFailure.invalidInput
        }

        let pointCount = Int(readUInt32LE(from: headerBytes, at: 20))
        guard pointCount >= 0, pointCount <= maxPointCount else {
            throw TrainingFailure.invalidInput
        }

        let sessionID = UUID(uuid: (
            headerBytes[4], headerBytes[5], headerBytes[6], headerBytes[7],
            headerBytes[8], headerBytes[9], headerBytes[10], headerBytes[11],
            headerBytes[12], headerBytes[13], headerBytes[14], headerBytes[15],
            headerBytes[16], headerBytes[17], headerBytes[18], headerBytes[19]
        ))

        let compressedPayload = data.dropFirst(headerByteCount)
        guard !compressedPayload.isEmpty else {
            throw TrainingFailure.invalidInput
        }

        let decompressed: Data
        do {
            decompressed = try (Data(compressedPayload) as NSData).decompressed(using: .lzfse) as Data
        } catch {
            throw TrainingFailure.invalidInput
        }

        let expectedByteCount = pointCount * pointByteCount
        guard decompressed.count == expectedByteCount else {
            throw TrainingFailure.invalidInput
        }

        let rawBytes = [UInt8](decompressed)
        var points: [RouteTrackPoint] = []
        points.reserveCapacity(pointCount)

        for index in 0..<pointCount {
            let base = index * pointByteCount
            let latitude = readDoubleLE(from: rawBytes, at: base)
            let longitude = readDoubleLE(from: rawBytes, at: base + 8)
            let elapsed = Double(readFloatLE(from: rawBytes, at: base + 16))
            let altitude = Double(readFloatLE(from: rawBytes, at: base + 20))
            let horizontalAccuracy = Double(readFloatLE(from: rawBytes, at: base + 24))
            let speed = Double(readFloatLE(from: rawBytes, at: base + 28))

            let point = RouteTrackPoint(
                elapsedSeconds: elapsed,
                latitude: latitude,
                longitude: longitude,
                altitudeMeters: altitude,
                horizontalAccuracyMeters: horizontalAccuracy,
                speedMetersPerSecond: speed
            )
            guard point.isValidForWireEncoding else {
                throw TrainingFailure.invalidInput
            }
            points.append(point)
        }

        return DecodedRouteTrack(sessionID: sessionID, activityKind: activityKind, points: points)
    }

    // MARK: - Alignment-Safe Little-Endian Helpers

    private static func writeUInt32LE(_ value: UInt32, into buffer: inout [UInt8], at offset: Int) {
        buffer[offset] = UInt8(value & 0xFF)
        buffer[offset + 1] = UInt8((value >> 8) & 0xFF)
        buffer[offset + 2] = UInt8((value >> 16) & 0xFF)
        buffer[offset + 3] = UInt8((value >> 24) & 0xFF)
    }

    private static func writeFloatLE(_ value: Float, into buffer: inout [UInt8], at offset: Int) {
        writeUInt32LE(value.bitPattern, into: &buffer, at: offset)
    }

    private static func writeDoubleLE(_ value: Double, into buffer: inout [UInt8], at offset: Int) {
        let bits = value.bitPattern
        for shift in 0..<8 {
            buffer[offset + shift] = UInt8((bits >> (shift * 8)) & 0xFF)
        }
    }

    private static func readUInt32LE(from bytes: [UInt8], at offset: Int) -> UInt32 {
        UInt32(bytes[offset])
            | (UInt32(bytes[offset + 1]) << 8)
            | (UInt32(bytes[offset + 2]) << 16)
            | (UInt32(bytes[offset + 3]) << 24)
    }

    private static func readFloatLE(from bytes: [UInt8], at offset: Int) -> Float {
        Float(bitPattern: readUInt32LE(from: bytes, at: offset))
    }

    private static func readDoubleLE(from bytes: [UInt8], at offset: Int) -> Double {
        var bits: UInt64 = 0
        for shift in 0..<8 {
            bits |= UInt64(bytes[offset + shift]) << (shift * 8)
        }
        return Double(bitPattern: bits)
    }
}

/// 室外步行/跑步轨迹距离与移动配速分析器（Haversine + GPS 精度与跳点过滤）。
public enum RouteTrackAnalyzer {
    public static let earthRadiusMeters: Double = 6_371_000.0
    public static let maxHorizontalAccuracyMeters: Double = 30.0
    public static let maxPlausibleSpeedMetersPerSecond: Double = 12.0
    public static let recentPaceWindowSeconds: Double = 20.0
    public static let minMovingSpeedMetersPerSecond: Double = 0.3
    public static let minWindowDistanceMeters: Double = 10.0

    /// 按 Haversine 公式计算两个 WGS-84 经纬度点之间的球面距离（米）。
    public static func haversineMeters(
        lat1: Double,
        lon1: Double,
        lat2: Double,
        lon2: Double
    ) -> Double {
        guard lat1.isFinite, lon1.isFinite, lat2.isFinite, lon2.isFinite,
              (-90.0...90.0).contains(lat1), (-90.0...90.0).contains(lat2),
              (-180.0...180.0).contains(lon1), (-180.0...180.0).contains(lon2) else {
            return 0
        }
        let degToRad = Double.pi / 180.0
        let dLat = (lat2 - lat1) * degToRad
        let dLon = (lon2 - lon1) * degToRad
        let rLat1 = lat1 * degToRad
        let rLat2 = lat2 * degToRad

        let sinHalfLat = sin(dLat * 0.5)
        let sinHalfLon = sin(dLon * 0.5)
        let a = sinHalfLat * sinHalfLat + cos(rLat1) * cos(rLat2) * sinHalfLon * sinHalfLon
        let clampedA = min(1.0, max(0.0, a))
        let c = 2.0 * atan2(clampedA.squareRoot(), (1.0 - clampedA).squareRoot())
        return earthRadiusMeters * c
    }

    private struct AcceptedSegment {
        let endElapsed: Double
        let dt: Double
        let distanceMeters: Double
    }

    /// 过滤低精度（`hAcc <= 0 || hAcc > 30 m`）与 GPS 漂移跳点（`> 12 m/s`），汇总距离与移动配速。
    public static func computeMetrics(
        points: [RouteTrackPoint],
        activeElapsedSeconds: Double,
        isPaused: Bool,
        stepCount: Int?,
        cadenceStepsPerMinute: Double?,
        isLocationAvailable: Bool
    ) -> CardioMetrics {
        let sanitizedSteps = stepCount.flatMap { $0 >= 0 ? $0 : nil }
        let sanitizedCadence = cadenceStepsPerMinute.flatMap { ($0.isFinite && $0 >= 0) ? $0 : nil }

        var anchor: RouteTrackPoint?
        var acceptedPointCount = 0
        var totalDistance = 0.0
        var segments: [AcceptedSegment] = []

        for point in points {
            guard point.isCoordinateValid,
                  point.elapsedSeconds.isFinite,
                  point.elapsedSeconds >= 0,
                  point.horizontalAccuracyMeters.isFinite,
                  point.horizontalAccuracyMeters > 0,
                  point.horizontalAccuracyMeters <= maxHorizontalAccuracyMeters,
                  point.speedMetersPerSecond.isFinite,
                  point.speedMetersPerSecond <= maxPlausibleSpeedMetersPerSecond else {
                continue
            }

            guard let previous = anchor else {
                anchor = point
                acceptedPointCount = 1
                continue
            }

            let dt = point.elapsedSeconds - previous.elapsedSeconds
            guard dt > 0 else {
                continue
            }

            let segmentDistance = haversineMeters(
                lat1: previous.latitude,
                lon1: previous.longitude,
                lat2: point.latitude,
                lon2: point.longitude
            )
            let impliedSpeed = segmentDistance / dt
            guard impliedSpeed.isFinite, impliedSpeed <= maxPlausibleSpeedMetersPerSecond else {
                // 跳过 GPS 漂移跳点，保留上一个有效锚点。
                continue
            }

            totalDistance += segmentDistance
            segments.append(AcceptedSegment(endElapsed: point.elapsedSeconds, dt: dt, distanceMeters: segmentDistance))
            anchor = point
            acceptedPointCount += 1
        }

        let distanceMeters: Double? = acceptedPointCount > 0 ? totalDistance : nil

        let pace: Double?
        let qualityValid = acceptedPointCount >= 2 && totalDistance > 0 && activeElapsedSeconds.isFinite && activeElapsedSeconds > 0
        if isPaused || !qualityValid {
            pace = nil
        } else if let latestElapsed = segments.last?.endElapsed {
            let windowCutoff = latestElapsed - recentPaceWindowSeconds
            var windowDistance = 0.0
            var windowDuration = 0.0
            for segment in segments.reversed() {
                if segment.endElapsed <= windowCutoff {
                    break
                }
                windowDistance += segment.distanceMeters
                windowDuration += segment.dt
            }

            if windowDuration > 0,
               windowDistance >= minWindowDistanceMeters,
               (windowDistance / windowDuration) > minMovingSpeedMetersPerSecond {
                pace = CardioMetrics.paceSecondsPerKm(
                    distanceMeters: windowDistance,
                    activeSeconds: windowDuration,
                    isPaused: false,
                    qualityValid: true
                )
            } else {
                pace = CardioMetrics.paceSecondsPerKm(
                    distanceMeters: totalDistance,
                    activeSeconds: activeElapsedSeconds,
                    isPaused: false,
                    qualityValid: true
                )
            }
        } else {
            pace = nil
        }

        return CardioMetrics(
            distanceMeters: distanceMeters,
            paceSecondsPerKm: pace,
            stepCount: sanitizedSteps,
            cadenceStepsPerMinute: sanitizedCadence,
            gpsPointCount: acceptedPointCount,
            isLocationAvailable: isLocationAvailable
        )
    }
}
