import Foundation
import TrainingCore
#if canImport(WatchConnectivity)
import WatchConnectivity
#endif

/// 可注入测试替身的 WatchConnectivity 底层传输接口。
/// 协议仅传递 `Data`（通过 `transferUserInfo(["lymmaEvent": data])` 发送），避免非 Sendable 字典跨并发域。
protocol WatchEventTransport: Sendable {
    func enqueueUserInfoEvent(_ data: Data) throws(TrainingFailure)
}

/// 手机侧双端可靠事件同步适配器（S2）。
/// 与 `LocalJournal` 待发队列协同：仅投递已关联会话的 `setConfirmed` / `setDeleted`，
/// 在途按 `eventID` 去重，收到匹配会话的 `watch -> phone` `ack` 后原子核销。
actor PhoneConnectivityAdapter {
    static let userInfoKey = "lymmaEvent"

    private struct ConfirmedPayloadWire: Codable, Sendable {
        let setID: UUID
        let revision: Int
        let exerciseID: String
        let exerciseVersion: Int
        let confirmedReps: Int
        let restUntilUTC: Date?
    }

    private struct DeletedPayloadWire: Codable, Sendable {
        let setID: UUID
        let revision: Int
    }

    private struct AckPayloadWire: Codable, Sendable {
        let ackedEventID: UUID
    }

    private struct EnvelopeWire<Payload: Codable & Sendable>: Codable, Sendable {
        let schema: Int
        let eventID: UUID
        let sessionID: UUID
        let source: String
        let sequence: Int64
        let recordedAtUTC: Date
        let elapsedMs: Int64
        let kind: String
        let payload: Payload
    }

    private let journal: LocalJournal
    private let transport: any WatchEventTransport
    private var inFlightEventIDs = Set<UUID>()
    private var linkedSessionID: UUID?

    init(journal: LocalJournal, transport: any WatchEventTransport) {
        self.journal = journal
        self.transport = transport
    }

    /// 显式绑定已确认关联的会话（禁止按时间相近自动认领）。
    func linkSession(_ sessionID: UUID?) {
        linkedSessionID = sessionID
        inFlightEventIDs.removeAll()
    }

    /// 将当前已关联会话的待发事件投递至系统可靠队列，同 `eventID` 在途不重复入队。
    @discardableResult
    func flushPendingEvents(includeInFlightRetry: Bool = false) async throws(TrainingFailure) -> Int {
        guard let sessionID = linkedSessionID else { return 0 }
        let pending = try await journal.pendingSyncEvents(for: sessionID)
        var sentCount = 0

        for event in pending {
            if !includeInFlightRetry && inFlightEventIDs.contains(event.eventID) {
                continue
            }
            let data = try encodeOutgoing(event)
            try transport.enqueueUserInfoEvent(data)
            inFlightEventIDs.insert(event.eventID)
            sentCount += 1
        }
        return sentCount
    }

    /// 处理从手表收到的 `lymmaEvent` 原始 JSON（目前消费 `ack` 回执）。
    /// 未知版本、错误来源、错误会话或损坏正文一律安全忽略，不覆盖本机记录。
    @discardableResult
    func receiveIncomingEventData(_ data: Data) async throws(TrainingFailure) -> Bool {
        guard let sessionID = linkedSessionID else { return false }
        let decoder = Self.makeISO8601Decoder()
        guard let ack = try? decoder.decode(EnvelopeWire<AckPayloadWire>.self, from: data),
              ack.schema == 1,
              ack.source == "watch",
              ack.kind == "ack",
              ack.sessionID == sessionID,
              ack.sequence > 0,
              ack.elapsedMs >= 0 else {
            return false
        }
        try await journal.acknowledgeSyncEvent(
            eventID: ack.payload.ackedEventID,
            sessionID: sessionID
        )
        inFlightEventIDs.remove(ack.payload.ackedEventID)
        return true
    }

    func encodeOutgoing(_ event: PendingSyncEvent) throws(TrainingFailure) -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601

        switch event.kind {
        case .setConfirmed:
            guard let exerciseID = event.exerciseID,
                  let exerciseVersion = event.exerciseVersion,
                  let confirmedReps = event.confirmedReps else {
                throw .invalidInput
            }
            let wire = EnvelopeWire(
                schema: 1,
                eventID: event.eventID,
                sessionID: event.sessionID,
                source: "phone",
                sequence: event.sequence,
                recordedAtUTC: event.recordedAtUTC,
                elapsedMs: event.elapsedMs,
                kind: "setConfirmed",
                payload: ConfirmedPayloadWire(
                    setID: event.setID,
                    revision: event.revision,
                    exerciseID: exerciseID,
                    exerciseVersion: exerciseVersion,
                    confirmedReps: confirmedReps,
                    restUntilUTC: event.restUntilUTC
                )
            )
            guard let data = try? encoder.encode(wire),
                  (try? TrainingEvent.decode(data, for: event.sessionID)) != nil else {
                throw .invalidInput
            }
            return data

        case .setDeleted:
            let wire = EnvelopeWire(
                schema: 1,
                eventID: event.eventID,
                sessionID: event.sessionID,
                source: "phone",
                sequence: event.sequence,
                recordedAtUTC: event.recordedAtUTC,
                elapsedMs: event.elapsedMs,
                kind: "setDeleted",
                payload: DeletedPayloadWire(
                    setID: event.setID,
                    revision: event.revision
                )
            )
            guard let data = try? encoder.encode(wire) else {
                throw .invalidInput
            }
            return data
        }
    }

    private static func makeISO8601Decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            let format = Date.ISO8601FormatStyle()
            guard let date = try? format.parse(text), format.format(date) == text else {
                throw TrainingFailure.invalidInput
            }
            return date
        }
        return decoder
    }
}

#if canImport(WatchConnectivity)
/// 系统 `WCSession` 传输封装（接收端回调通过闭包转发到 `PhoneConnectivityAdapter`）。
final class SystemWatchEventTransport: NSObject, WatchEventTransport, WCSessionDelegate, @unchecked Sendable {
    private let onReceive: @Sendable (Data) -> Void

    init(onReceive: @escaping @Sendable (Data) -> Void) {
        self.onReceive = onReceive
        super.init()
        if WCSession.isSupported() {
            let session = WCSession.default
            session.delegate = self
            session.activate()
        }
    }

    func enqueueUserInfoEvent(_ data: Data) throws(TrainingFailure) {
        guard WCSession.isSupported() else { throw .unavailable }
        let session = WCSession.default
        guard session.activationState == .activated else { throw .unavailable }
        session.transferUserInfo([PhoneConnectivityAdapter.userInfoKey: data])
    }

    func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: (any Error)?
    ) {}

    #if os(iOS)
    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }
    #endif

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        guard let data = userInfo[PhoneConnectivityAdapter.userInfoKey] as? Data else { return }
        onReceive(data)
    }
}
#endif
