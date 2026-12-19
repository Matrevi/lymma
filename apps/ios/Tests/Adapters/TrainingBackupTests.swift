#if DEBUG
import Foundation
import XCTest
import TrainingCore
import WatchConnectivity
@testable import LymmaPhone

final class TrainingBackupTests: XCTestCase {
    private func folder() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return root
    }

    @MainActor func testRestartRetryAndHandoff() async throws {
        let root = try folder()
        let account = UUID()
        let run = "qa-" + UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(16).lowercased()
        let draft = TrainingBackupCommand.fixture(run: run)
        let outbox = try TrainingBackupQueue(directory: root, binding: account, generation: 1)
        try await outbox.enqueue(draft)
        try await outbox.enqueue(draft)
        let now = Date(timeIntervalSince1970: 1000)
        let retry = try await outbox.flush(now: now) { _ in .init(code: 429, retryAfter: 30) }
        XCTAssertEqual(retry, .waiting)
        let reopened = try TrainingBackupQueue(directory: root, binding: account, generation: 1)
        let early = try await reopened.flush(now: now.addingTimeInterval(29)) { _ in XCTFail(); return .init(code: 201) }
        XCTAssertEqual(early, .waiting)
        let result = try await reopened.flush(now: now.addingTimeInterval(31)) { payload in
            XCTAssertEqual(payload, draft)
            // 仅输出固定合成夹具。CI 不能传入真实账号、训练或凭据。
            if payload == .fixture(run: run) {
                print("LYMMA_SYNTHETIC_REQUEST=" + (try JSONEncoder().encode(payload)).base64EncodedString())
            }
            return .init(code: 201)
        }
        XCTAssertEqual(result, .sent)
        let empty = try await reopened.flush { _ in XCTFail(); return .init(code: 500) }
        XCTAssertEqual(empty, .empty)
    }

    @MainActor func testBindingRevocationAndPermanentFailures() async throws {
        let root = try folder()
        let a = UUID()
        let draft = TrainingBackupCommand.fixture(run: "qa-1234567890abcdef")
        let queue = try TrainingBackupQueue(directory: root, binding: a, generation: 1)
        try await queue.enqueue(draft)
        for (account, generation) in [(UUID(), 1), (a, 2)] {
            let other = try TrainingBackupQueue(directory: root, binding: account, generation: generation)
            let state = try await other.flush { _ in XCTFail(); return .init(code: 200) }
            XCTAssertEqual(state, .empty)
        }
        let auth = try await queue.flush { _ in .init(code: 401) }
        XCTAssertEqual(auth, .reauthenticate)
        let paused = try await queue.flush { _ in XCTFail(); return .init(code: 200) }
        XCTAssertEqual(paused, .reauthenticate)
        let next = try TrainingBackupQueue(directory: root, binding: a, generation: 1)
        let conflict = try await next.flush { _ in .init(code: 412) }
        XCTAssertEqual(conflict, .conflict)
        try await next.revoke()
        let revoked = try await next.flush { _ in XCTFail(); return .init(code: 200) }
        XCTAssertEqual(revoked, .revoked)
        let restored = try TrainingBackupQueue(directory: root, binding: a, generation: 1)
        let empty = try await restored.flush { _ in XCTFail(); return .init(code: 200) }
        XCTAssertEqual(empty, .empty)
    }

    @MainActor func testRevocationWinsDuringSend() async throws {
        let q = try TrainingBackupQueue(directory: folder(), binding: UUID(), generation: 1)
        try await q.enqueue(.fixture(run: "qa-1234567890abcdef"))
        let result = try await q.flush { _ in
            try await q.revoke()
            return .init(code: 201)
        }
        XCTAssertEqual(result, .revoked)
    }

    @MainActor func testBoundedRetries() async throws {
        let q = try TrainingBackupQueue(directory: folder(), binding: UUID(), generation: 1)
        try await q.enqueue(.fixture(run: "qa-1234567890abcdef"))
        for n in 0..<5 {
            let state = try await q.flush(now: Date(timeIntervalSince1970: Double(n * 100))) { _ in
                throw URLError(.timedOut)
            }
            XCTAssertEqual(state, n == 4 ? .exhausted : .waiting)
        }
        let halted = try await q.flush { _ in XCTFail(); return .init(code: 200) }
        XCTAssertEqual(halted, .exhausted)
    }

    @MainActor func testReadOnlyWatchStatus() async throws {
        guard ProcessInfo.processInfo.environment["LYMMA_STAGING_DEVICE_CHECK"] == "1" else {
            throw XCTSkip("仅在已配对真机上执行")
        }
        let transport = SystemWatchLiveLinkTransport()
        try XCTSkipUnless(WCSession.isSupported(), "设备没有 WatchConnectivity")
        if WCSession.default.delegate == nil { transport.activate() }
        for _ in 0..<90 {
            if transport.connectionState.isReachable { break }
            try await Task.sleep(for: .milliseconds(500))
        }
        let state = transport.connectionState
        XCTAssertTrue(state.isActivated)
        XCTAssertTrue(state.isPaired)
        XCTAssertTrue(state.isWatchAppInstalled)
        XCTAssertTrue(state.isReachable)
        guard state.isReachable else { return }
        let reply = await transport.sendCommand(.status)
        XCTAssertTrue(reply?.ok == true)
    }

    @MainActor func testStagingDevicePaths() async throws {
        guard ProcessInfo.processInfo.environment["LYMMA_STAGING_DEVICE_CHECK"] == "1" else {
            throw XCTSkip("显式指定预发布真机联测后执行")
        }
        let endpoint = try XCTUnwrap(URL(string: "https://atomhouse.cn/api/v1/workspaces/hbi2cm7g/apps/lymmacoretest/fn/training"))
        let http = try await TrainingBackupHTTP().submit(.fixture(run: "qa-0123456789abcdef"), endpoint: endpoint)
        XCTAssertTrue([401, 403].contains(http.code))
        print("LYMMA_ANONYMOUS_HTTP=\(http.code)")
    }

    func testStrictRehearsalEnvelopeAndReceipt() throws {
        let packet: [String: Any] = [
            "kind": "lymma.qa.recording.v1", "run": "qa-1234567890abcdef", "counts": [0, 4, 8],
            "item": ["schema": 1, "id": "00000000-0000-4000-8000-000000000001",
                     "exercise": "bodyweight-squat", "finishedAt": "2026-01-01T00:00:00Z", "reps": 8]
        ]
        let data = try XCTUnwrap(PairedReplay.decode(packet))
        XCTAssertNil(PairedReplay.decode(packet.merging(["health": true], uniquingKeysWith: { _, b in b })))
        XCTAssertNil(PairedReplay.decode(packet.merging(["counts": [0, 4, 7]], uniquingKeysWith: { _, b in b })))
        let challenge = UUID()
        let url = try data.address(state: challenge)
        XCTAssertEqual(url.host, "atomhouse.cn")
        XCTAssertEqual(url.path, "/api/v1/site-auth")
        let destination = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first?.value)
        XCTAssertEqual(URL(string: destination)?.host, "hbi2cm7g-lymmadevice.web.atomhouse.cn")
        let result = try XCTUnwrap(URL(string: "lymma-qa://receipt?run=qa-1234567890abcdef&state=" + challenge.uuidString + "&version=5"))
        let link = try data.address(state: challenge, site: .link)
        let page = try XCTUnwrap(URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems?.first?.value)
        XCTAssertEqual(URL(string: page)?.host, "hbi2cm7g-lymmalink.web.atomhouse.cn")
        let receipt = try XCTUnwrap(URL(string: result.absoluteString.replacingOccurrences(of: "version=5", with: "version=link1")))
        XCTAssertTrue(data.accepts(receipt, state: challenge, site: .link))
        XCTAssertFalse(data.accepts(receipt, state: UUID(), site: .link))
        XCTAssertFalse(data.accepts(receipt, state: challenge))
        XCTAssertFalse(data.accepts(result, state: challenge, site: .link))
        XCTAssertTrue(data.accepts(result, state: challenge))
        XCTAssertFalse(data.accepts(result, state: UUID()))
        XCTAssertFalse(data.accepts(try XCTUnwrap(URL(string: result.absoluteString + "&version=5")), state: challenge))
    }

    @MainActor func testPairedReplay() async throws {
        let opts = ProcessInfo.processInfo.environment
        guard opts["LYMMA_STAGING_DEVICE_CHECK"] == "1" else { throw XCTSkip("仅指定双端合成联测") }
        let client = PairedCloudRehearsal()
        let root = try folder()
        let received = try await client.receive(folder: root)
        XCTAssertTrue(received.valid)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path).count, 1)
        print("LYMMA_WATCH_REPLAY=" + received.run)
        if opts["LYMMA_INTERACTIVE_CLOUD"] == "1" {
            let sent = try await client.send()
            XCTAssertEqual(sent, .sent)
        }
        await client.close()
    }

    @MainActor func testMealSlotMapping() {
        XCTAssertEqual(MealSlot.allCases.map(\.coreSlot), [.breakfast, .lunch, .afternoonRefuel, .dinner, .lateLightSnack])
    }
}
#endif
