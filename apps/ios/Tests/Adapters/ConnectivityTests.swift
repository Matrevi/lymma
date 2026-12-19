import Foundation
import Testing
import TrainingCore
@testable import LymmaPhone

private final class RecordingWatchTransport: WatchEventTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var _sent: [Data] = []

    var sent: [Data] {
        lock.lock()
        defer { lock.unlock() }
        return _sent
    }

    func enqueueUserInfoEvent(_ data: Data) throws(TrainingFailure) {
        lock.lock()
        defer { lock.unlock() }
        _sent.append(data)
    }
}

@Test func flushesConfirmedEventCompatibleWithTrainingEventAndClearsOnMatchingAck() async throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }

    let finishedAt = Date(timeIntervalSince1970: 1_766_044_800) // 2026-12-18T08:00:00Z
    let confirmedAt = finishedAt.addingTimeInterval(9)
    let sessionID = UUID()

    let journal = LocalJournal(
        folder: folder,
        restTargetSeconds: 60,
        now: { confirmedAt },
        sessionElapsedMs: { _ in 69_000 }
    )
    let transport = RecordingWatchTransport()
    let adapter = PhoneConnectivityAdapter(journal: journal, transport: transport)

    let draft = SetDraft(
        setID: UUID(),
        sessionID: sessionID,
        exerciseID: "bodyweight-squat",
        exerciseVersion: 1,
        finishedAt: finishedAt,
        detectedReps: nil
    )
    _ = try await journal.confirm(draft, reps: 8, expectedRevision: 0)

    // 未显式关联会话前不得投递
    #expect(try await adapter.flushPendingEvents() == 0)
    #expect(transport.sent.isEmpty)

    // 关联后首次投递 1 条，并在途去重避免重复入队
    await adapter.linkSession(sessionID)
    #expect(try await adapter.flushPendingEvents() == 1)
    #expect(try await adapter.flushPendingEvents() == 0)
    #expect(transport.sent.count == 1)

    // 使用 WB 的 TrainingEvent.decode 反向核验格式完全兼容
    let decoded = try TrainingEvent.decode(transport.sent[0], for: sessionID)
    #expect(decoded.payload.confirmedReps == 8)
    #expect(decoded.payload.restUntilUTC?.timeIntervalSince(decoded.recordedAtUTC) == 51)

    // 模拟丢回执触发重试（使用原 eventID）
    #expect(try await adapter.flushPendingEvents(includeInFlightRetry: true) == 1)
    let retried = try TrainingEvent.decode(transport.sent[1], for: sessionID)
    #expect(retried.eventID == decoded.eventID)

    // 错误会话或未知版本的回执不得核销待发项
    let wrongSessionAck = Data("""
    {
      "schema": 1,
      "eventID": "\(UUID().uuidString)",
      "sessionID": "\(UUID().uuidString)",
      "source": "watch",
      "sequence": 1,
      "recordedAtUTC": "2026-12-18T08:00:10Z",
      "elapsedMs": 70000,
      "kind": "ack",
      "payload": { "ackedEventID": "\(decoded.eventID.uuidString)" }
    }
    """.utf8)
    #expect(try await adapter.receiveIncomingEventData(wrongSessionAck) == false)
    #expect(try await journal.pendingSyncEvents(for: sessionID).count == 1)

    let unknownSchemaAck = Data("""
    {
      "schema": 2,
      "eventID": "\(UUID().uuidString)",
      "sessionID": "\(sessionID.uuidString)",
      "source": "watch",
      "sequence": 1,
      "recordedAtUTC": "2026-12-18T08:00:10Z",
      "elapsedMs": 70000,
      "kind": "ack",
      "payload": { "ackedEventID": "\(decoded.eventID.uuidString)" }
    }
    """.utf8)
    #expect(try await adapter.receiveIncomingEventData(unknownSchemaAck) == false)
    #expect(try await journal.pendingSyncEvents(for: sessionID).count == 1)

    // 匹配的 watch ack 原子核销待发项，重复 ack 幂等
    let validAck = Data("""
    {
      "schema": 1,
      "eventID": "\(UUID().uuidString)",
      "sessionID": "\(sessionID.uuidString)",
      "source": "watch",
      "sequence": 1,
      "recordedAtUTC": "2026-12-18T08:00:10Z",
      "elapsedMs": 70000,
      "kind": "ack",
      "payload": { "ackedEventID": "\(decoded.eventID.uuidString)" }
    }
    """.utf8)
    #expect(try await adapter.receiveIncomingEventData(validAck) == true)
    #expect(try await journal.pendingSyncEvents(for: sessionID).isEmpty)
    #expect(try await adapter.receiveIncomingEventData(validAck) == true)
}
