import Foundation

/// 手表佩戴侧。未知时不强行推断单臂动作或双侧对称。
public enum WearWristSide: String, Codable, Sendable, Equatable {
    case left
    case right
    case unknown
}

/// 跨端显式关联握手载荷（用于 `sendMessage["lymmaControl"]`）。
public struct SessionHandshake: Codable, Sendable, Equatable {
    public let protocolVersion: Int
    public let sessionID: UUID
    public let initiator: SyncSource
    public let activityType: String
    public let issuedAtUTC: Date
    public let senderClockUnixMs: Int64

    public init(
        protocolVersion: Int = 1,
        sessionID: UUID,
        initiator: SyncSource,
        activityType: String = "traditionalStrengthTraining",
        issuedAtUTC: Date,
        senderClockUnixMs: Int64
    ) {
        self.protocolVersion = protocolVersion
        self.sessionID = sessionID
        self.initiator = initiator
        self.activityType = activityType
        self.issuedAtUTC = issuedAtUTC
        self.senderClockUnixMs = senderClockUnixMs
    }

    /// 估算接收端相对发送端的单向时钟偏差（毫秒，正值表示接收端时钟快于发送端）。
    public func estimatedClockOffsetMs(receiverUnixMs: Int64) -> Int64 {
        receiverUnixMs - senderClockUnixMs
    }

    /// 估算接收端相对发送端的时钟偏差（秒）。
    public func estimatedClockSkewSeconds(receiverUnixMs: Int64) -> TimeInterval {
        Double(estimatedClockOffsetMs(receiverUnixMs: receiverUnixMs)) / 1000.0
    }
}

/// 表端经 `updateApplicationContext["lymmaContext"]` 同步给手机的可覆盖 UI 镜像快照。
/// 仅用于实时状态展示，不得作为训练或组记录已保存的依据。
public struct WatchContextSnapshot: Codable, Sendable, Equatable {
    public let schema: Int
    public let sessionID: UUID?
    public let phaseRaw: String
    public let elapsedMs: Int64
    public let isPaused: Bool
    public let heartRateBPM: Double?
    public let activeKcal: Double?
    public let lastConfirmedReps: Int?
    public let restUntilUTC: Date?
    public let wearSide: WearWristSide
    public let requestedTelemetryHz: Int
    public let actualTelemetryHz: Double?
    public let updatedAtUTC: Date
    public let activityKind: WorkoutActivityKind?
    public let distanceMeters: Double?
    public let paceSecondsPerKm: Double?
    public let candidateReps: Int?
    public let candidatePendingReview: Bool?

    public init(
        schema: Int = 1,
        sessionID: UUID?,
        phaseRaw: String,
        elapsedMs: Int64,
        isPaused: Bool,
        heartRateBPM: Double? = nil,
        activeKcal: Double? = nil,
        lastConfirmedReps: Int? = nil,
        restUntilUTC: Date? = nil,
        wearSide: WearWristSide = .unknown,
        requestedTelemetryHz: Int = 50,
        actualTelemetryHz: Double? = nil,
        updatedAtUTC: Date,
        activityKind: WorkoutActivityKind? = nil,
        distanceMeters: Double? = nil,
        paceSecondsPerKm: Double? = nil,
        candidateReps: Int? = nil,
        candidatePendingReview: Bool? = nil
    ) {
        self.schema = schema
        self.sessionID = sessionID
        self.phaseRaw = phaseRaw
        self.elapsedMs = elapsedMs
        self.isPaused = isPaused
        self.heartRateBPM = heartRateBPM
        self.activeKcal = activeKcal
        self.lastConfirmedReps = lastConfirmedReps
        self.restUntilUTC = restUntilUTC
        self.wearSide = wearSide
        self.requestedTelemetryHz = requestedTelemetryHz
        self.actualTelemetryHz = actualTelemetryHz
        self.updatedAtUTC = updatedAtUTC
        self.activityKind = activityKind
        self.distanceMeters = distanceMeters
        self.paceSecondsPerKm = paceSecondsPerKm
        self.candidateReps = candidateReps
        self.candidatePendingReview = candidatePendingReview
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    public static func decode(_ data: Data) throws -> Self {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(Self.self, from: data)
    }
}

/// 经 `sendMessage["lymmaControl"]` 发送的即时控制与显式握手指令。
public enum WatchControlCommand: Codable, Sendable, Equatable {
    case status
    case pause
    case resume
    case end
    case proposeLink(SessionHandshake)
    case confirmLink(SessionHandshake)
    case unlink(sessionID: UUID)
    case skipRest(sessionID: UUID)
    case extendRest(sessionID: UUID, seconds: Int)

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    public static func decode(_ data: Data) throws -> Self {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(Self.self, from: data)
    }
}

/// `sendMessage["lymmaControl"]` 的即时应答载荷。
public struct WatchControlReply: Codable, Sendable, Equatable {
    public let schema: Int
    public let ok: Bool
    public let sessionID: UUID?
    public let phaseRaw: String
    public let elapsedMs: Int64
    public let isPaused: Bool
    public let linkedSessionID: UUID?
    public let errorCode: String?
    public let repliedAtUnixMs: Int64

    public init(
        schema: Int = 1,
        ok: Bool,
        sessionID: UUID?,
        phaseRaw: String,
        elapsedMs: Int64,
        isPaused: Bool,
        linkedSessionID: UUID? = nil,
        errorCode: String? = nil,
        repliedAtUnixMs: Int64
    ) {
        self.schema = schema
        self.ok = ok
        self.sessionID = sessionID
        self.phaseRaw = phaseRaw
        self.elapsedMs = elapsedMs
        self.isPaused = isPaused
        self.linkedSessionID = linkedSessionID
        self.errorCode = errorCode
        self.repliedAtUnixMs = repliedAtUnixMs
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    public static func decode(_ data: Data) throws -> Self {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(Self.self, from: data)
    }
}

/// WatchConnectivity 跨端通道保留键名。
public enum ConnectivityKeys {
    public static let eventUserInfoKey = "lymmaEvent"
    public static let controlMessageKey = "lymmaControl"
    public static let contextMirrorKey = "lymmaContext"
    public static let segmentUserInfoKey = "lymmaSegment"
    public static let fileKindKey = "kind"
    public static let fileSessionIDKey = "sessionID"
    public static let routeFileKind = "lwr1"
    public static let mtraceFileKind = "mtrace"
}
