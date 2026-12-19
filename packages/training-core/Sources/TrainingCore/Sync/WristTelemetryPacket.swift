import Foundation

/// 50 Hz `LWM1` 腕部遥测包标志位。
public struct WristTelemetryFlags: OptionSet, Sendable, Equatable {
    public let rawValue: UInt8

    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    public static let wristLeft       = WristTelemetryFlags(rawValue: 1 << 0)
    public static let crownTowardHand = WristTelemetryFlags(rawValue: 1 << 1)
    public static let calibrated      = WristTelemetryFlags(rawValue: 1 << 2)
    public static let hasGapBefore    = WristTelemetryFlags(rawValue: 1 << 3)
    public static let wristRight      = WristTelemetryFlags(rawValue: 1 << 4)
}

/// 单条 54 字节腕部惯性采样（旋转速率单位 `deg/s`，用户加速度单位 `g`，重力打包为 `Int16` × `16384`）。
public struct WristMotionSample: Sendable, Equatable {
    public static let gravityScale: Float = 16384.0

    public let monotonicMs: Int64
    public let qx: Float
    public let qy: Float
    public let qz: Float
    public let qw: Float
    /// 旋转速率（度/秒）。
    public let rx: Float
    public let ry: Float
    public let rz: Float
    /// 用户加速度（原单位 `g`）。
    public let ax: Float
    public let ay: Float
    public let az: Float
    /// 压缩重力向量（`g * 16384`，有符号 16 位定点数）。
    public let gravityPackedX: Int16
    public let gravityPackedY: Int16
    public let gravityPackedZ: Int16

    public var angularSpeedDegPerSec: Double {
        let x = Double(rx)
        let y = Double(ry)
        let z = Double(rz)
        return (x * x + y * y + z * z).squareRoot()
    }

    public var gravityG: (x: Float, y: Float, z: Float) {
        (
            Float(gravityPackedX) / Self.gravityScale,
            Float(gravityPackedY) / Self.gravityScale,
            Float(gravityPackedZ) / Self.gravityScale
        )
    }

    public var isFinite: Bool {
        qx.isFinite && qy.isFinite && qz.isFinite && qw.isFinite
            && rx.isFinite && ry.isFinite && rz.isFinite
            && ax.isFinite && ay.isFinite && az.isFinite
    }

    public init(
        monotonicMs: Int64,
        qx: Float,
        qy: Float,
        qz: Float,
        qw: Float,
        rx: Float,
        ry: Float,
        rz: Float,
        ax: Float,
        ay: Float,
        az: Float,
        gravityPackedX: Int16,
        gravityPackedY: Int16,
        gravityPackedZ: Int16
    ) {
        self.monotonicMs = monotonicMs
        self.qx = qx
        self.qy = qy
        self.qz = qz
        self.qw = qw
        self.rx = rx
        self.ry = ry
        self.rz = rz
        self.ax = ax
        self.ay = ay
        self.az = az
        self.gravityPackedX = gravityPackedX
        self.gravityPackedY = gravityPackedY
        self.gravityPackedZ = gravityPackedZ
    }

    public init(
        monotonicMs: Int64,
        qx: Float,
        qy: Float,
        qz: Float,
        qw: Float,
        rx: Float,
        ry: Float,
        rz: Float,
        ax: Float,
        ay: Float,
        az: Float,
        gx: Float,
        gy: Float,
        gz: Float
    ) {
        self.init(
            monotonicMs: monotonicMs,
            qx: qx,
            qy: qy,
            qz: qz,
            qw: qw,
            rx: rx,
            ry: ry,
            rz: rz,
            ax: ax,
            ay: ay,
            az: az,
            gravityPackedX: Self.packGravity(gx),
            gravityPackedY: Self.packGravity(gy),
            gravityPackedZ: Self.packGravity(gz)
        )
    }

    public static func radiansPerSecondToDegrees(_ radPerSec: Double) -> Float {
        Float(radPerSec * (180.0 / Double.pi))
    }

    public static func packGravity(_ gValue: Float) -> Int16 {
        guard gValue.isFinite else { return 0 }
        let scaled = (Double(gValue) * Double(gravityScale)).rounded()
        if scaled >= Double(Int16.max) { return Int16.max }
        if scaled <= Double(Int16.min) { return Int16.min }
        return Int16(scaled)
    }
}

/// 精确 576 字节 `LWM1` 小端定长二进制腕部遥测包（36 B 头 + 10 × 54 B 采样槽）。
public struct WristTelemetryPacket: Sendable, Equatable {
    public static let magic: [UInt8] = [0x4C, 0x57, 0x4D, 0x31] // "LWM1"
    public static let headerByteCount = 36
    public static let sampleByteCount = 54
    public static let maxSamplesPerPacket = 10
    public static let wireByteCount = 576

    public let sessionID: UUID
    public let sequence: UInt32
    public let firstSampleIndex: UInt32
    public let flags: WristTelemetryFlags
    public let requestedRateHz: UInt16
    public let actualRateDeciHz: UInt16
    public let droppedPackets: UInt16
    public let samples: [WristMotionSample]

    public var sampleCount: UInt8 { UInt8(samples.count) }
    public var actualRateHz: Double { Double(actualRateDeciHz) / 10.0 }

    public init(
        sessionID: UUID,
        sequence: UInt32,
        firstSampleIndex: UInt32,
        flags: WristTelemetryFlags = [],
        requestedRateHz: UInt16 = 50,
        actualRateDeciHz: UInt16 = 500,
        droppedPackets: UInt16 = 0,
        samples: [WristMotionSample]
    ) {
        self.sessionID = sessionID
        self.sequence = sequence
        self.firstSampleIndex = firstSampleIndex
        self.flags = flags
        self.requestedRateHz = requestedRateHz
        self.actualRateDeciHz = actualRateDeciHz
        self.droppedPackets = droppedPackets
        self.samples = samples
    }

    public func encoded() throws -> Data {
        guard !samples.isEmpty,
              samples.count <= Self.maxSamplesPerPacket,
              requestedRateHz > 0 else {
            throw TrainingFailure.invalidInput
        }
        for sample in samples {
            guard sample.monotonicMs >= 0, sample.isFinite else {
                throw TrainingFailure.invalidInput
            }
        }

        var buffer = [UInt8](repeating: 0, count: Self.wireByteCount)

        // [0..3] Magic "LWM1"
        buffer[0] = Self.magic[0]
        buffer[1] = Self.magic[1]
        buffer[2] = Self.magic[2]
        buffer[3] = Self.magic[3]

        // [4..19] 16-byte UUID
        let uuidBytes = sessionID.uuid
        withUnsafeBytes(of: uuidBytes) { raw in
            for idx in 0..<16 {
                buffer[4 + idx] = raw[idx]
            }
        }

        // [20..23] UInt32 LE sequence
        Self.writeUInt32LE(sequence, into: &buffer, at: 20)
        // [24..27] UInt32 LE firstSampleIndex
        Self.writeUInt32LE(firstSampleIndex, into: &buffer, at: 24)
        // [28] UInt8 sampleCount
        buffer[28] = UInt8(samples.count)
        // [29] UInt8 flags
        buffer[29] = flags.rawValue
        // [30..31] UInt16 LE requestedRateHz
        Self.writeUInt16LE(requestedRateHz, into: &buffer, at: 30)
        // [32..33] UInt16 LE actualRateDeciHz
        Self.writeUInt16LE(actualRateDeciHz, into: &buffer, at: 32)
        // [34..35] UInt16 LE droppedPackets
        Self.writeUInt16LE(droppedPackets, into: &buffer, at: 34)

        // [36..575] 10 × 54 B slots (unused trailing slots remain zero-padded)
        for (index, sample) in samples.enumerated() {
            let base = Self.headerByteCount + index * Self.sampleByteCount
            Self.writeInt64LE(sample.monotonicMs, into: &buffer, at: base)
            Self.writeFloatLE(sample.qx, into: &buffer, at: base + 8)
            Self.writeFloatLE(sample.qy, into: &buffer, at: base + 12)
            Self.writeFloatLE(sample.qz, into: &buffer, at: base + 16)
            Self.writeFloatLE(sample.qw, into: &buffer, at: base + 20)
            Self.writeFloatLE(sample.rx, into: &buffer, at: base + 24)
            Self.writeFloatLE(sample.ry, into: &buffer, at: base + 28)
            Self.writeFloatLE(sample.rz, into: &buffer, at: base + 32)
            Self.writeFloatLE(sample.ax, into: &buffer, at: base + 36)
            Self.writeFloatLE(sample.ay, into: &buffer, at: base + 40)
            Self.writeFloatLE(sample.az, into: &buffer, at: base + 44)
            Self.writeInt16LE(sample.gravityPackedX, into: &buffer, at: base + 48)
            Self.writeInt16LE(sample.gravityPackedY, into: &buffer, at: base + 50)
            Self.writeInt16LE(sample.gravityPackedZ, into: &buffer, at: base + 52)
        }

        return Data(buffer)
    }

    public static func decode(_ data: Data) throws -> Self {
        guard data.count == Self.wireByteCount else {
            throw TrainingFailure.invalidInput
        }
        let bytes = [UInt8](data)
        guard bytes[0] == magic[0],
              bytes[1] == magic[1],
              bytes[2] == magic[2],
              bytes[3] == magic[3] else {
            throw TrainingFailure.invalidInput
        }

        let uuid = UUID(uuid: (
            bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11],
            bytes[12], bytes[13], bytes[14], bytes[15],
            bytes[16], bytes[17], bytes[18], bytes[19]
        ))

        let sequence = readUInt32LE(from: bytes, at: 20)
        let firstSampleIndex = readUInt32LE(from: bytes, at: 24)
        let count = Int(bytes[28])
        guard count >= 1, count <= Self.maxSamplesPerPacket else {
            throw TrainingFailure.invalidInput
        }
        let flags = WristTelemetryFlags(rawValue: bytes[29])
        let requestedRateHz = readUInt16LE(from: bytes, at: 30)
        guard requestedRateHz > 0 else {
            throw TrainingFailure.invalidInput
        }
        let actualRateDeciHz = readUInt16LE(from: bytes, at: 32)
        let droppedPackets = readUInt16LE(from: bytes, at: 34)

        var decodedSamples: [WristMotionSample] = []
        decodedSamples.reserveCapacity(count)

        for index in 0..<count {
            let base = Self.headerByteCount + index * Self.sampleByteCount
            let monotonicMs = readInt64LE(from: bytes, at: base)
            let qx = readFloatLE(from: bytes, at: base + 8)
            let qy = readFloatLE(from: bytes, at: base + 12)
            let qz = readFloatLE(from: bytes, at: base + 16)
            let qw = readFloatLE(from: bytes, at: base + 20)
            let rx = readFloatLE(from: bytes, at: base + 24)
            let ry = readFloatLE(from: bytes, at: base + 28)
            let rz = readFloatLE(from: bytes, at: base + 32)
            let ax = readFloatLE(from: bytes, at: base + 36)
            let ay = readFloatLE(from: bytes, at: base + 40)
            let az = readFloatLE(from: bytes, at: base + 44)
            let gx = readInt16LE(from: bytes, at: base + 48)
            let gy = readInt16LE(from: bytes, at: base + 50)
            let gz = readInt16LE(from: bytes, at: base + 52)

            let sample = WristMotionSample(
                monotonicMs: monotonicMs,
                qx: qx, qy: qy, qz: qz, qw: qw,
                rx: rx, ry: ry, rz: rz,
                ax: ax, ay: ay, az: az,
                gravityPackedX: gx,
                gravityPackedY: gy,
                gravityPackedZ: gz
            )
            guard sample.monotonicMs >= 0, sample.isFinite else {
                throw TrainingFailure.invalidInput
            }
            decodedSamples.append(sample)
        }

        return WristTelemetryPacket(
            sessionID: uuid,
            sequence: sequence,
            firstSampleIndex: firstSampleIndex,
            flags: flags,
            requestedRateHz: requestedRateHz,
            actualRateDeciHz: actualRateDeciHz,
            droppedPackets: droppedPackets,
            samples: decodedSamples
        )
    }

    // MARK: - Alignment-Safe Little-Endian Helpers

    private static func writeUInt16LE(_ value: UInt16, into buffer: inout [UInt8], at offset: Int) {
        buffer[offset] = UInt8(value & 0xFF)
        buffer[offset + 1] = UInt8((value >> 8) & 0xFF)
    }

    private static func writeInt16LE(_ value: Int16, into buffer: inout [UInt8], at offset: Int) {
        writeUInt16LE(UInt16(bitPattern: value), into: &buffer, at: offset)
    }

    private static func writeUInt32LE(_ value: UInt32, into buffer: inout [UInt8], at offset: Int) {
        buffer[offset] = UInt8(value & 0xFF)
        buffer[offset + 1] = UInt8((value >> 8) & 0xFF)
        buffer[offset + 2] = UInt8((value >> 16) & 0xFF)
        buffer[offset + 3] = UInt8((value >> 24) & 0xFF)
    }

    private static func writeFloatLE(_ value: Float, into buffer: inout [UInt8], at offset: Int) {
        writeUInt32LE(value.bitPattern, into: &buffer, at: offset)
    }

    private static func writeInt64LE(_ value: Int64, into buffer: inout [UInt8], at offset: Int) {
        let bits = UInt64(bitPattern: value)
        for shift in 0..<8 {
            buffer[offset + shift] = UInt8((bits >> (shift * 8)) & 0xFF)
        }
    }

    private static func readUInt16LE(from bytes: [UInt8], at offset: Int) -> UInt16 {
        UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
    }

    private static func readInt16LE(from bytes: [UInt8], at offset: Int) -> Int16 {
        Int16(bitPattern: readUInt16LE(from: bytes, at: offset))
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

    private static func readInt64LE(from bytes: [UInt8], at offset: Int) -> Int64 {
        var bits: UInt64 = 0
        for shift in 0..<8 {
            bits |= UInt64(bytes[offset + shift]) << (shift * 8)
        }
        return Int64(bitPattern: bits)
    }
}

/// 供手表次页与手机专业视图展示的腕部遥测实时摘要。缺测字段保留 `nil`，不伪造零值。
public struct WristTelemetrySummary: Sendable, Equatable {
    public let requestedRateHz: Int
    public let actualRateHz: Double?
    public let sampleCount: Int
    public let maxGapMs: Int64?
    public let droppedPackets: Int
    public let currentAngularVelocityDegPerSec: Double?
    public let peakAngularVelocityDegPerSec: Double?
    public let hasGap: Bool

    public static let unavailable = WristTelemetrySummary(
        requestedRateHz: 50,
        actualRateHz: nil,
        sampleCount: 0,
        maxGapMs: nil,
        droppedPackets: 0,
        currentAngularVelocityDegPerSec: nil,
        peakAngularVelocityDegPerSec: nil,
        hasGap: false
    )

    public init(
        requestedRateHz: Int,
        actualRateHz: Double?,
        sampleCount: Int,
        maxGapMs: Int64?,
        droppedPackets: Int,
        currentAngularVelocityDegPerSec: Double?,
        peakAngularVelocityDegPerSec: Double?,
        hasGap: Bool
    ) {
        self.requestedRateHz = requestedRateHz
        self.actualRateHz = actualRateHz
        self.sampleCount = sampleCount
        self.maxGapMs = maxGapMs
        self.droppedPackets = droppedPackets
        self.currentAngularVelocityDegPerSec = currentAngularVelocityDegPerSec
        self.peakAngularVelocityDegPerSec = peakAngularVelocityDegPerSec
        self.hasGap = hasGap
    }
}

/// 有界腕部遥测环形缓冲：按包序号去重、统计丢包与最大缺口、绝不跨缺口插值。
public struct WristTelemetryRingBuffer: Sendable {
    public let capacity: Int
    public let gapThresholdMs: Int64
    public private(set) var sessionID: UUID?
    public private(set) var samples: [WristMotionSample]
    public private(set) var requestedRateHz: Int
    public private(set) var maxGapMs: Int64?
    public private(set) var hasGap: Bool

    private var expectedSessionID: UUID?
    private var lastSequence: UInt32?
    private var senderReportedDroppedPackets: Int
    private var sequenceGapDroppedPackets: Int
    private var totalIngestedSamples: Int

    public var droppedPackets: Int {
        senderReportedDroppedPackets + sequenceGapDroppedPackets
    }

    public var summary: WristTelemetrySummary {
        guard !samples.isEmpty else {
            return WristTelemetrySummary(
                requestedRateHz: requestedRateHz,
                actualRateHz: nil,
                sampleCount: 0,
                maxGapMs: maxGapMs,
                droppedPackets: droppedPackets,
                currentAngularVelocityDegPerSec: nil,
                peakAngularVelocityDegPerSec: nil,
                hasGap: hasGap
            )
        }

        let actualRateHz: Double?
        if samples.count >= 2,
           let first = samples.first,
           let last = samples.last,
           last.monotonicMs > first.monotonicMs {
            let spanSeconds = Double(last.monotonicMs - first.monotonicMs) / 1000.0
            actualRateHz = Double(samples.count - 1) / spanSeconds
        } else {
            actualRateHz = nil
        }

        let currentAngVel = samples.last?.angularSpeedDegPerSec
        let peakAngVel = samples.map(\.angularSpeedDegPerSec).max()

        return WristTelemetrySummary(
            requestedRateHz: requestedRateHz,
            actualRateHz: actualRateHz,
            sampleCount: totalIngestedSamples,
            maxGapMs: maxGapMs,
            droppedPackets: droppedPackets,
            currentAngularVelocityDegPerSec: currentAngVel,
            peakAngularVelocityDegPerSec: peakAngVel,
            hasGap: hasGap
        )
    }

    public init(
        capacity: Int = 500,
        gapThresholdMs: Int64 = 100,
        expectedSessionID: UUID? = nil
    ) {
        self.capacity = max(1, capacity)
        self.gapThresholdMs = max(1, gapThresholdMs)
        self.expectedSessionID = expectedSessionID
        self.sessionID = expectedSessionID
        self.samples = []
        self.requestedRateHz = 50
        self.maxGapMs = nil
        self.hasGap = false
        self.lastSequence = nil
        self.senderReportedDroppedPackets = 0
        self.sequenceGapDroppedPackets = 0
        self.totalIngestedSamples = 0
    }

    public mutating func reset(expectedSessionID: UUID? = nil) {
        self.expectedSessionID = expectedSessionID
        self.sessionID = expectedSessionID
        self.samples = []
        self.requestedRateHz = 50
        self.maxGapMs = nil
        self.hasGap = false
        self.lastSequence = nil
        self.senderReportedDroppedPackets = 0
        self.sequenceGapDroppedPackets = 0
        self.totalIngestedSamples = 0
    }

    /// 写入一包已解码的遥测数据。若重复、乱序或会话不匹配则返回 `false`。
    @discardableResult
    public mutating func ingest(_ packet: WristTelemetryPacket) -> Bool {
        guard !packet.samples.isEmpty else { return false }

        if let expected = expectedSessionID, packet.sessionID != expected {
            return false
        }

        if let currentSession = sessionID, currentSession != packet.sessionID {
            // 未锁定预期会话时，切换到新会话并清空旧会话缓冲。
            reset(expectedSessionID: nil)
        }
        sessionID = packet.sessionID

        if let prevSeq = lastSequence {
            if packet.sequence <= prevSeq {
                return false
            }
            if packet.sequence > prevSeq + 1 {
                sequenceGapDroppedPackets += Int(packet.sequence - prevSeq - 1)
                hasGap = true
            }
        }
        lastSequence = packet.sequence
        requestedRateHz = Int(packet.requestedRateHz)
        senderReportedDroppedPackets = max(senderReportedDroppedPackets, Int(packet.droppedPackets))

        if packet.flags.contains(.hasGapBefore) {
            hasGap = true
        }

        for sample in packet.samples {
            guard sample.monotonicMs >= 0, sample.isFinite else { continue }
            if let last = samples.last {
                let delta = sample.monotonicMs - last.monotonicMs
                if delta <= 0 {
                    // 非单调或重复时间戳，不插值也不破坏单调性。
                    hasGap = true
                    continue
                }
                maxGapMs = max(maxGapMs ?? 0, delta)
                if delta > gapThresholdMs {
                    hasGap = true
                }
            }
            samples.append(sample)
            totalIngestedSamples += 1
        }

        if samples.count > capacity {
            samples.removeFirst(samples.count - capacity)
        }
        return true
    }
}
