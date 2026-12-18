import Foundation

/// 跨端可靠事件来源设备。
public enum SyncSource: String, Codable, Sendable, Equatable {
    case phone
    case watch
}

/// Plane 1 可靠控制面支持的消息类型。
public enum SyncEventKind: String, Codable, Sendable, Equatable {
    case setConfirmed
    case setDeleted
    case ack
}

/// 手机端发往手表端的组删除墓碑载荷。
public struct SetDeletion: Codable, Sendable, Equatable {
    public let setID: UUID
    public let revision: Int

    public init(setID: UUID, revision: Int) {
        self.setID = setID
        self.revision = revision
    }
}

/// 手表端完成本地持久化后回发给手机端的事件回执载荷。
public struct EventAck: Codable, Sendable, Equatable {
    public let ackedEventID: UUID

    public init(ackedEventID: UUID) {
        self.ackedEventID = ackedEventID
    }
}

/// Plane 1 可靠控制面类型化载荷。
public enum SyncPayload: Sendable, Equatable {
    case setConfirmed(TrainingEvent.Confirmation)
    case setDeleted(SetDeletion)
    case ack(EventAck)

    public var kind: SyncEventKind {
        switch self {
        case .setConfirmed: return .setConfirmed
        case .setDeleted: return .setDeleted
        case .ack: return .ack
        }
    }
}

/// Plane 1 信封解码错误。`unsupportedSchema` 与 `unsupportedKind` 先于通用解码失败判定。
public enum SyncDecodeError: Error, Sendable, Equatable {
    case unsupportedSchema(Int)
    case unsupportedKind(String)
    case sessionMismatch(expected: UUID, actual: UUID)
    case wrongSource(expected: SyncSource, actual: SyncSource)
    case invalidPayload
}

enum StrictISO8601 {
    static func parse(_ text: String) -> Date? {
        let style = Date.ISO8601FormatStyle(timeZone: .gmt)
        guard let date = try? style.parse(text), style.format(date) == text else {
            return nil
        }
        return date
    }

    static func format(_ date: Date) -> String {
        Date.ISO8601FormatStyle(timeZone: .gmt).format(truncateToWholeSecond(date))
    }

    static func truncateToWholeSecond(_ date: Date) -> Date {
        Date(timeIntervalSince1970: floor(date.timeIntervalSince1970))
    }
}

/// Plane 1 (`transferUserInfo["lymmaEvent"]`) 完整 v1 信封编解码模型。
public struct SyncEnvelope: Sendable, Equatable, Codable {
    public static let currentSchema = 1

    public let schema: Int
    public let eventID: UUID
    public let sessionID: UUID
    public let source: SyncSource
    public let sequence: Int64
    public let elapsedMs: Int64
    public let recordedAtUTC: Date
    public let payload: SyncPayload

    public var kind: SyncEventKind { payload.kind }

    public init(
        schema: Int = SyncEnvelope.currentSchema,
        eventID: UUID = UUID(),
        sessionID: UUID,
        source: SyncSource,
        sequence: Int64,
        elapsedMs: Int64,
        recordedAtUTC: Date,
        payload: SyncPayload
    ) throws(TrainingFailure) {
        guard schema == Self.currentSchema,
              sequence > 0,
              elapsedMs >= 0,
              source == Self.expectedSource(for: payload.kind) else {
            throw .invalidInput
        }
        let normalizedPayload: SyncPayload
        switch payload {
        case .setConfirmed(let confirmation):
            guard confirmation.revision > 0,
                  confirmation.confirmedReps > 0,
                  confirmation.exerciseVersion > 0,
                  !confirmation.exerciseID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw .invalidInput
            }
            let normalizedRest = confirmation.restUntilUTC.map(StrictISO8601.truncateToWholeSecond)
            normalizedPayload = .setConfirmed(try TrainingEvent.Confirmation(
                setID: confirmation.setID,
                revision: confirmation.revision,
                exerciseID: confirmation.exerciseID,
                exerciseVersion: confirmation.exerciseVersion,
                confirmedReps: confirmation.confirmedReps,
                restUntilUTC: normalizedRest
            ))
        case .setDeleted(let deletion):
            guard deletion.revision > 0 else {
                throw .invalidInput
            }
            normalizedPayload = .setDeleted(deletion)
        case .ack(let ack):
            normalizedPayload = .ack(ack)
        }
        self.schema = schema
        self.eventID = eventID
        self.sessionID = sessionID
        self.source = source
        self.sequence = sequence
        self.elapsedMs = elapsedMs
        self.recordedAtUTC = StrictISO8601.truncateToWholeSecond(recordedAtUTC)
        self.payload = normalizedPayload
    }

    private init(
        validatedSchema: Int,
        eventID: UUID,
        sessionID: UUID,
        source: SyncSource,
        sequence: Int64,
        elapsedMs: Int64,
        recordedAtUTC: Date,
        payload: SyncPayload
    ) {
        self.schema = validatedSchema
        self.eventID = eventID
        self.sessionID = sessionID
        self.source = source
        self.sequence = sequence
        self.elapsedMs = elapsedMs
        self.recordedAtUTC = recordedAtUTC
        self.payload = payload
    }

    public static func expectedSource(for kind: SyncEventKind) -> SyncSource {
        switch kind {
        case .setConfirmed, .setDeleted:
            return .phone
        case .ack:
            return .watch
        }
    }

    private struct SchemaProbe: Decodable {
        let schema: Int
    }

    private struct KindProbe: Decodable {
        let kind: String
    }

    private struct HeaderProbe: Decodable {
        let eventID: UUID
        let sessionID: UUID
        let source: String
        let sequence: Int64
        let elapsedMs: Int64
        let recordedAtUTC: String
    }

    private struct ConfirmationWire: Codable {
        let setID: UUID
        let revision: Int
        let exerciseID: String
        let exerciseVersion: Int
        let confirmedReps: Int
        let restUntilUTC: String?
    }

    private struct PayloadWrapper<T: Decodable>: Decodable {
        let payload: T
    }

    private enum CodingKeys: String, CodingKey {
        case schema
        case eventID
        case sessionID
        case source
        case sequence
        case elapsedMs
        case recordedAtUTC
        case kind
        case payload
    }

    public static func decode(_ data: Data, expectedSessionID: UUID? = nil) throws(SyncDecodeError) -> Self {
        let decoder = JSONDecoder()

        let schemaProbe: SchemaProbe
        do {
            schemaProbe = try decoder.decode(SchemaProbe.self, from: data)
        } catch {
            throw .invalidPayload
        }
        guard schemaProbe.schema == Self.currentSchema else {
            throw .unsupportedSchema(schemaProbe.schema)
        }

        let kindProbe: KindProbe
        do {
            kindProbe = try decoder.decode(KindProbe.self, from: data)
        } catch {
            throw .invalidPayload
        }
        guard let kind = SyncEventKind(rawValue: kindProbe.kind) else {
            throw .unsupportedKind(kindProbe.kind)
        }

        let header: HeaderProbe
        do {
            header = try decoder.decode(HeaderProbe.self, from: data)
        } catch {
            throw .invalidPayload
        }

        guard let parsedSource = SyncSource(rawValue: header.source) else {
            throw .invalidPayload
        }
        let expectedSrc = Self.expectedSource(for: kind)
        guard parsedSource == expectedSrc else {
            throw .wrongSource(expected: expectedSrc, actual: parsedSource)
        }

        if let expectedSessionID, header.sessionID != expectedSessionID {
            throw .sessionMismatch(expected: expectedSessionID, actual: header.sessionID)
        }

        guard header.sequence > 0,
              header.elapsedMs >= 0,
              let recordedAtUTC = StrictISO8601.parse(header.recordedAtUTC) else {
            throw .invalidPayload
        }

        let decodedPayload: SyncPayload
        switch kind {
        case .setConfirmed:
            let wrapped: PayloadWrapper<ConfirmationWire>
            do {
                wrapped = try decoder.decode(PayloadWrapper<ConfirmationWire>.self, from: data)
            } catch {
                throw .invalidPayload
            }
            let wire = wrapped.payload
            var parsedRest: Date?
            if let restText = wire.restUntilUTC {
                guard let restDate = StrictISO8601.parse(restText) else {
                    throw .invalidPayload
                }
                parsedRest = restDate
            }
            guard let confirmation = try? TrainingEvent.Confirmation(
                setID: wire.setID,
                revision: wire.revision,
                exerciseID: wire.exerciseID,
                exerciseVersion: wire.exerciseVersion,
                confirmedReps: wire.confirmedReps,
                restUntilUTC: parsedRest
            ) else {
                throw .invalidPayload
            }
            decodedPayload = .setConfirmed(confirmation)

        case .setDeleted:
            let wrapped: PayloadWrapper<SetDeletion>
            do {
                wrapped = try decoder.decode(PayloadWrapper<SetDeletion>.self, from: data)
            } catch {
                throw .invalidPayload
            }
            guard wrapped.payload.revision > 0 else {
                throw .invalidPayload
            }
            decodedPayload = .setDeleted(wrapped.payload)

        case .ack:
            let wrapped: PayloadWrapper<EventAck>
            do {
                wrapped = try decoder.decode(PayloadWrapper<EventAck>.self, from: data)
            } catch {
                throw .invalidPayload
            }
            decodedPayload = .ack(wrapped.payload)
        }

        return SyncEnvelope(
            validatedSchema: schemaProbe.schema,
            eventID: header.eventID,
            sessionID: header.sessionID,
            source: parsedSource,
            sequence: header.sequence,
            elapsedMs: header.elapsedMs,
            recordedAtUTC: recordedAtUTC,
            payload: decodedPayload
        )
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let schema = try container.decode(Int.self, forKey: .schema)
        guard schema == Self.currentSchema else {
            throw SyncDecodeError.unsupportedSchema(schema)
        }
        let rawKind = try container.decode(String.self, forKey: .kind)
        guard let kind = SyncEventKind(rawValue: rawKind) else {
            throw SyncDecodeError.unsupportedKind(rawKind)
        }
        let eventID = try container.decode(UUID.self, forKey: .eventID)
        let sessionID = try container.decode(UUID.self, forKey: .sessionID)
        let rawSource = try container.decode(String.self, forKey: .source)
        guard let parsedSource = SyncSource(rawValue: rawSource) else {
            throw SyncDecodeError.invalidPayload
        }
        let expectedSrc = Self.expectedSource(for: kind)
        guard parsedSource == expectedSrc else {
            throw SyncDecodeError.wrongSource(expected: expectedSrc, actual: parsedSource)
        }
        let sequence = try container.decode(Int64.self, forKey: .sequence)
        let elapsedMs = try container.decode(Int64.self, forKey: .elapsedMs)
        let recordedText = try container.decode(String.self, forKey: .recordedAtUTC)
        guard sequence > 0,
              elapsedMs >= 0,
              let recordedAtUTC = StrictISO8601.parse(recordedText) else {
            throw SyncDecodeError.invalidPayload
        }

        let decodedPayload: SyncPayload
        switch kind {
        case .setConfirmed:
            let wire = try container.decode(ConfirmationWire.self, forKey: .payload)
            var parsedRest: Date?
            if let restText = wire.restUntilUTC {
                guard let restDate = StrictISO8601.parse(restText) else {
                    throw SyncDecodeError.invalidPayload
                }
                parsedRest = restDate
            }
            guard let confirmation = try? TrainingEvent.Confirmation(
                setID: wire.setID,
                revision: wire.revision,
                exerciseID: wire.exerciseID,
                exerciseVersion: wire.exerciseVersion,
                confirmedReps: wire.confirmedReps,
                restUntilUTC: parsedRest
            ) else {
                throw SyncDecodeError.invalidPayload
            }
            decodedPayload = .setConfirmed(confirmation)

        case .setDeleted:
            let deletion = try container.decode(SetDeletion.self, forKey: .payload)
            guard deletion.revision > 0 else {
                throw SyncDecodeError.invalidPayload
            }
            decodedPayload = .setDeleted(deletion)

        case .ack:
            let ack = try container.decode(EventAck.self, forKey: .payload)
            decodedPayload = .ack(ack)
        }

        self.init(
            validatedSchema: schema,
            eventID: eventID,
            sessionID: sessionID,
            source: parsedSource,
            sequence: sequence,
            elapsedMs: elapsedMs,
            recordedAtUTC: recordedAtUTC,
            payload: decodedPayload
        )
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schema, forKey: .schema)
        try container.encode(eventID, forKey: .eventID)
        try container.encode(sessionID, forKey: .sessionID)
        try container.encode(source, forKey: .source)
        try container.encode(sequence, forKey: .sequence)
        try container.encode(elapsedMs, forKey: .elapsedMs)
        try container.encode(StrictISO8601.format(recordedAtUTC), forKey: .recordedAtUTC)
        try container.encode(kind, forKey: .kind)
        switch payload {
        case .setConfirmed(let confirmation):
            let wire = ConfirmationWire(
                setID: confirmation.setID,
                revision: confirmation.revision,
                exerciseID: confirmation.exerciseID,
                exerciseVersion: confirmation.exerciseVersion,
                confirmedReps: confirmation.confirmedReps,
                restUntilUTC: confirmation.restUntilUTC.map(StrictISO8601.format)
            )
            try container.encode(wire, forKey: .payload)
        case .setDeleted(let deletion):
            try container.encode(deletion, forKey: .payload)
        case .ack(let ack):
            try container.encode(ack, forKey: .payload)
        }
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }
}
