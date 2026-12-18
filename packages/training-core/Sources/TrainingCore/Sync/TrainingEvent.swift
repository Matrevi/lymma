import Foundation

/// v1 首个可交换事件。只有与已关联会话一致的手机确认消息才交给调用方。
public struct TrainingEvent: Sendable {
    public struct Confirmation: Codable, Sendable {
        public let setID: UUID
        public let revision: Int
        public let exerciseID: String
        public let exerciseVersion: Int
        public let confirmedReps: Int
        public let restUntilUTC: Date?
    }

    private struct Envelope: Codable, Sendable {
        let schema: Int
        let eventID, sessionID: UUID
        let source, kind: String
        let sequence, elapsedMs: Int64
        let recordedAtUTC: Date
        let payload: Confirmation
    }

    private let message: Envelope
    public var eventID: UUID { message.eventID }
    public var sessionID: UUID { message.sessionID }
    public var sequence: Int64 { message.sequence }
    public var elapsedMs: Int64 { message.elapsedMs }
    public var recordedAtUTC: Date { message.recordedAtUTC }
    public var payload: Confirmation { message.payload }

    public static func decode(_ data: Data, for sessionID: UUID) throws -> Self {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            let format = Date.ISO8601FormatStyle()
            guard let date = try? format.parse(text), format.format(date) == text else {
                throw TrainingFailure.invalidInput
            }
            return date
        }
        let value = try decoder.decode(Envelope.self, from: data)
        let set = value.payload
        guard value.schema == 1, value.kind == "setConfirmed", value.source == "phone",
              value.sessionID == sessionID, value.sequence > 0, value.elapsedMs >= 0,
              set.revision > 0, set.confirmedReps > 0, set.exerciseVersion > 0,
              !set.exerciseID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw TrainingFailure.invalidInput
        }
        return Self(message: value)
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(message)
    }
}
