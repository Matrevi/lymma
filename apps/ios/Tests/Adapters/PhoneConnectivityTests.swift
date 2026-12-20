import Foundation
import HealthKit
import os
import Testing
import TrainingCore
@testable import LymmaPhone

// MARK: - Test Doubles

private final class TestClock: @unchecked Sendable {
    private let current: OSAllocatedUnfairLock<Date>

    init(_ start: Date = Date(timeIntervalSince1970: 1_797_580_800)) {
        self.current = OSAllocatedUnfairLock(initialState: start)
    }

    func now() -> Date {
        current.withLock { $0 }
    }

    func advance(by seconds: TimeInterval) {
        current.withLock { $0 = $0.addingTimeInterval(seconds) }
    }
}

private final class MockPhoneWatchTransport: PhoneWatchTransport, @unchecked Sendable {
    struct State {
        var isSupported = true
        var isActivated = false
        var isPaired = true
        var isWatchAppInstalled = true
        var isReachable = true
        var activateCallCount = 0
        var autoActivateOnCall = true
        var latestContext: [String: Data] = [:]
        var outstandingIDs: Set<UUID> = []
        var transferredUserInfos: [[String: Data]] = []
        var sentMessages: [[String: Data]] = []
        var eventHandler: (@Sendable (PhoneWatchTransportEvent) -> Void)?
        var onActivate: (@Sendable (MockPhoneWatchTransport) -> Void)?
        var messageResponder: (
            @Sendable ([String: Data], @escaping @Sendable ([String: Data]) -> Void, @escaping @Sendable (any Error) -> Void) -> Void
        )?
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    var isSupported: Bool { state.withLock { $0.isSupported } }
    var isActivated: Bool { state.withLock { $0.isActivated } }
    var isPaired: Bool { state.withLock { $0.isPaired } }
    var isWatchAppInstalled: Bool { state.withLock { $0.isWatchAppInstalled } }
    var isReachable: Bool { state.withLock { $0.isReachable } }

    var activateCallCount: Int { state.withLock { $0.activateCallCount } }
    var transferredUserInfos: [[String: Data]] { state.withLock { $0.transferredUserInfos } }
    var sentMessages: [[String: Data]] { state.withLock { $0.sentMessages } }

    func configure(_ mutate: (inout State) -> Void) {
        state.withLockUnchecked { mutate(&$0) }
    }

    func setEventHandler(_ handler: (@Sendable (PhoneWatchTransportEvent) -> Void)?) {
        state.withLock { $0.eventHandler = handler }
    }

    func activate() {
        let onActivate: (@Sendable (MockPhoneWatchTransport) -> Void)? = state.withLock { current in
            current.activateCallCount += 1
            if current.autoActivateOnCall {
                current.isActivated = true
            }
            return current.onActivate
        }
        onActivate?(self)
    }

    func deactivate() {
        state.withLock {
            $0.eventHandler = nil
            $0.isActivated = false
        }
    }

    func outstandingEventIDs() -> Set<UUID> {
        state.withLock { $0.outstandingIDs }
    }

    func transferUserInfo(_ userInfo: [String: Data]) {
        state.withLock { current in
            current.transferredUserInfos.append(userInfo)
            if let raw = userInfo[ConnectivityKeys.eventUserInfoKey],
               let envelope = try? SyncEnvelope.decode(raw, expectedSessionID: nil) {
                current.outstandingIDs.insert(envelope.eventID)
            }
        }
    }

    func sendMessage(
        _ message: [String: Data],
        replyHandler: @escaping @Sendable ([String: Data]) -> Void,
        errorHandler: @escaping @Sendable (any Error) -> Void
    ) {
        let responder = state.withLock { current -> (
            @Sendable ([String: Data], @escaping @Sendable ([String: Data]) -> Void, @escaping @Sendable (any Error) -> Void) -> Void
        )? in
            current.sentMessages.append(message)
            return current.messageResponder
        }
        responder?(message, replyHandler, errorHandler)
    }

    func latestReceivedApplicationContext() -> [String: Data] {
        state.withLock { $0.latestContext }
    }

    func emit(_ event: PhoneWatchTransportEvent) {
        let handler = state.withLock { $0.eventHandler }
        handler?(event)
    }

    func clearOutstanding(_ eventID: UUID) {
        state.withLock { _ = $0.outstandingIDs.remove(eventID) }
    }
}

private final class MockWatchAppLauncher: WatchAppLaunching, @unchecked Sendable {
    private struct State {
        var launchCount = 0
        var launchedKinds: [WorkoutActivityKind] = []
        var errorToThrow: TrainingFailure?
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    var launchCount: Int { state.withLock { $0.launchCount } }
    var launchedKinds: [WorkoutActivityKind] { state.withLock { $0.launchedKinds } }

    func setError(_ error: TrainingFailure?) {
        state.withLock { $0.errorToThrow = error }
    }

    func launchWorkout(kind: WorkoutActivityKind) async throws(TrainingFailure) {
        let failure = state.withLock { current -> TrainingFailure? in
            current.launchCount += 1
            current.launchedKinds.append(kind)
            return current.errorToThrow
        }
        if let failure {
            throw failure
        }
    }
}

/// 模拟仅实现旧版 `launchStrengthWorkout()` 的测试替身，验证默认协议扩展向后兼容。
private final class LegacyStrengthOnlyWatchAppLauncher: WatchAppLaunching, @unchecked Sendable {
    private let strengthLaunchCount = OSAllocatedUnfairLock(initialState: 0)

    var count: Int { strengthLaunchCount.withLock { $0 } }

    func launchStrengthWorkout() async throws(TrainingFailure) {
        strengthLaunchCount.withLock { $0 += 1 }
    }
}

// MARK: - Helpers

private func makeTempFolder() -> URL {
    URL.temporaryDirectory.appending(path: "lymma-phone-link-\(UUID().uuidString)", directoryHint: .isDirectory)
}

private func makeSavedSet(
    setID: UUID = UUID(),
    sessionID: UUID? = nil,
    reps: Int = 8,
    revision: Int = 1,
    finishedAt: Date = Date(timeIntervalSince1970: 1_797_580_800),
    restUntil: Date? = Date(timeIntervalSince1970: 1_797_580_860)
) -> SavedSet {
    let draft = SetDraft(
        setID: setID,
        sessionID: sessionID,
        exerciseID: "bodyweight-squat",
        exerciseVersion: 1,
        finishedAt: finishedAt,
        detectedReps: nil
    )
    return SavedSet(draft: draft, confirmedReps: reps, revision: revision, restUntil: restUntil)
}

private func makeAckData(
    for eventID: UUID,
    sessionID: UUID,
    sequence: Int64 = 1,
    now: Date = Date(timeIntervalSince1970: 1_797_580_805)
) throws -> Data {
    let envelope = try SyncEnvelope(
        sessionID: sessionID,
        source: .watch,
        sequence: sequence,
        elapsedMs: 5_000,
        recordedAtUTC: now,
        payload: .ack(EventAck(ackedEventID: eventID))
    )
    return try envelope.encoded()
}

private func makeTelemetryPacket(
    sessionID: UUID,
    sequence: UInt32,
    startMonotonicMs: Int64,
    sampleCount: Int = 10,
    angularRateDegPerSec: Float = 90.0
) -> WristTelemetryPacket {
    let samples = (0..<sampleCount).map { index in
        WristMotionSample(
            monotonicMs: startMonotonicMs + Int64(index * 20),
            qx: 0, qy: 0, qz: 0, qw: 1,
            rx: angularRateDegPerSec, ry: 0, rz: 0,
            ax: 0.1, ay: 0.0, az: 0.0,
            gx: 0.0, gy: -1.0, gz: 0.0
        )
    }
    return WristTelemetryPacket(
        sessionID: sessionID,
        sequence: sequence,
        firstSampleIndex: (sequence - 1) * UInt32(sampleCount),
        flags: [.wristLeft, .calibrated],
        requestedRateHz: 50,
        actualRateDeciHz: 500,
        droppedPackets: 0,
        samples: samples
    )
}

private func installAutoConfirmResponder(
    on transport: MockPhoneWatchTransport,
    repliedAtUnixMs: Int64 = 1_797_580_800_000
) {
    transport.configure { state in
        state.messageResponder = { message, replyHandler, _ in
            guard let raw = message[ConnectivityKeys.controlMessageKey],
                  let command = try? WatchControlCommand.decode(raw) else {
                return
            }
            let linkedID: UUID?
            switch command {
            case .proposeLink(let handshake), .confirmLink(let handshake):
                linkedID = handshake.sessionID
            case .unlink:
                linkedID = nil
            default:
                linkedID = nil
            }
            let reply = WatchControlReply(
                ok: true,
                sessionID: linkedID,
                phaseRaw: "running",
                elapsedMs: 12_000,
                isPaused: false,
                linkedSessionID: linkedID,
                repliedAtUnixMs: repliedAtUnixMs
            )
            if let data = try? reply.encoded() {
                replyHandler([ConnectivityKeys.controlMessageKey: data])
            }
        }
    }
}

private func waitUntil(
    timeoutSeconds: TimeInterval = 2.0,
    condition: @escaping @Sendable () async -> Bool
) async -> Bool {
    let deadline = Date().addingTimeInterval(timeoutSeconds)
    while Date() < deadline {
        if await condition() {
            return true
        }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return await condition()
}

// MARK: - 1. PhoneOutboxStore Persistence, Backup Exclusion & Corrupt-File Guard

@Test func outboxStorePersistsAtomicallyExcludesBackupAndProtectsCorruptFiles() async throws {
    let folder = makeTempFolder()
    defer { try? FileManager.default.removeItem(at: folder) }

    let store = PhoneOutboxStore(folder: folder)
    let sessionID = UUID()
    var outbox = PhoneSyncOutbox(linkedSessionID: sessionID)
    let now = Date(timeIntervalSince1970: 1_797_580_800)
    let item = try outbox.enqueueSetConfirmed(
        setID: UUID(),
        revision: 1,
        exerciseID: "bodyweight-squat",
        exerciseVersion: 1,
        confirmedReps: 10,
        restUntilUTC: now.addingTimeInterval(60),
        sessionID: sessionID,
        elapsedMs: 30_000,
        recordedAtUTC: now
    )

    try await store.save(outbox)

    // 验证目录与文件均排除 iCloud 备份。
    let folderValues = try folder.resourceValues(forKeys: [.isExcludedFromBackupKey])
    let fileURL = await store.fileURL
    let fileValues = try fileURL.resourceValues(forKeys: [.isExcludedFromBackupKey])
    #expect(folderValues.isExcludedFromBackup == true)
    #expect(fileValues.isExcludedFromBackup == true)

    // 重建 store 后完整恢复待发事件。
    let reopened = PhoneOutboxStore(folder: folder)
    let loaded = try await reopened.load()
    #expect(loaded.linkedSessionID == sessionID)
    #expect(loaded.pending[item.envelope.eventID] == item)

    // 损坏 JSON：load 与 save 均抛 .damagedStore 且绝不覆盖损坏原件。
    let brokenFolder = makeTempFolder()
    defer { try? FileManager.default.removeItem(at: brokenFolder) }
    try FileManager.default.createDirectory(at: brokenFolder, withIntermediateDirectories: true)
    let brokenFile = brokenFolder.appending(path: "watch-outbox.json")
    let brokenBytes = Data("{corrupt-json".utf8)
    try brokenBytes.write(to: brokenFile)

    let brokenStore = PhoneOutboxStore(folder: brokenFolder)
    await #expect(throws: TrainingFailure.damagedStore) {
        _ = try await brokenStore.load()
    }
    await #expect(throws: TrainingFailure.damagedStore) {
        try await brokenStore.save(PhoneSyncOutbox())
    }
    #expect(try Data(contentsOf: brokenFile) == brokenBytes)

    // 高写入版本 minWriterSchema > 1：同样抛 .damagedStore 且不覆盖。
    let futureFolder = makeTempFolder()
    defer { try? FileManager.default.removeItem(at: futureFolder) }
    try FileManager.default.createDirectory(at: futureFolder, withIntermediateDirectories: true)
    let futureFile = futureFolder.appending(path: "watch-outbox.json")
    let futureRecord = PhoneOutboxRecord(storeSchema: 2, minWriterSchema: 2, outbox: PhoneSyncOutbox())
    let futureBytes = try JSONEncoder().encode(futureRecord)
    try futureBytes.write(to: futureFile)

    let futureStore = PhoneOutboxStore(folder: futureFolder)
    await #expect(throws: TrainingFailure.damagedStore) {
        _ = try await futureStore.load()
    }
    await #expect(throws: TrainingFailure.damagedStore) {
        try await futureStore.save(PhoneSyncOutbox())
    }
    #expect(try Data(contentsOf: futureFile) == futureBytes)
}

@Test func coldLaunchLoadsOutboxBeforeActivatingTransportSoImmediateAckMatches() async throws {
    let folder = makeTempFolder()
    defer { try? FileManager.default.removeItem(at: folder) }

    let sessionID = UUID()
    let now = Date(timeIntervalSince1970: 1_797_580_800)
    var persisted = PhoneSyncOutbox(linkedSessionID: sessionID)
    let pending = try persisted.enqueueSetConfirmed(
        setID: UUID(),
        revision: 1,
        exerciseID: "bodyweight-squat",
        exerciseVersion: 1,
        confirmedReps: 8,
        restUntilUTC: nil,
        sessionID: sessionID,
        elapsedMs: 10_000,
        recordedAtUTC: now
    )
    let store = PhoneOutboxStore(folder: folder)
    try await store.save(persisted)

    let ackData = try makeAckData(for: pending.envelope.eventID, sessionID: sessionID, now: now)
    let transport = MockPhoneWatchTransport()
    transport.configure { state in
        // 模拟冷启动 activate() 时系统立刻投递后台积压回执。
        state.onActivate = { mock in
            mock.emit(.receivedUserInfo([ConnectivityKeys.eventUserInfoKey: ackData]))
        }
    }

    let adapter = PhoneConnectivityAdapter(
        outboxStore: PhoneOutboxStore(folder: folder),
        transport: transport,
        launcher: MockWatchAppLauncher(),
        clock: { now }
    )
    await adapter.activate()

    let drained = await waitUntil {
        await adapter.currentLinkSnapshot().pendingEventCount == 0
    }
    #expect(drained)
    let reloaded = try await PhoneOutboxStore(folder: folder).load()
    #expect(reloaded.pending.isEmpty)
}

// MARK: - 2. Explicit Session Link & Watch Proposal Confirmation

@Test func explicitSessionLinkRequiredAndWatchProposalWaitsForConfirmation() async throws {
    let folder = makeTempFolder()
    defer { try? FileManager.default.removeItem(at: folder) }

    let clock = TestClock()
    let transport = MockPhoneWatchTransport()
    installAutoConfirmResponder(on: transport, repliedAtUnixMs: 1_797_580_800_000)

    let adapter = PhoneConnectivityAdapter(
        outboxStore: PhoneOutboxStore(folder: folder),
        transport: transport,
        launcher: MockWatchAppLauncher(),
        clock: { clock.now() }
    )
    await adapter.activate()

    let sessionA = UUID()
    let sessionB = UUID()
    let savedSet = makeSavedSet(reps: 8)

    // 未关联会话时拒绝入队。
    await #expect(throws: TrainingFailure.invalidInput) {
        try await adapter.enqueueSetConfirmed(savedSet, sessionID: sessionA, elapsedMs: 1_000)
    }
    await #expect(throws: TrainingFailure.invalidInput) {
        try await adapter.enqueueSetDeleted(setID: savedSet.draft.setID, revision: 2, sessionID: sessionA, elapsedMs: 2_000)
    }

    // 手表发来 .proposeLink：仅挂起 pendingWatchProposal，绝不自动认领！
    let watchClockMs = Int64((clock.now().timeIntervalSince1970 * 1000.0).rounded()) - 250
    let watchProposal = SessionHandshake(
        protocolVersion: 1,
        sessionID: sessionA,
        initiator: .watch,
        issuedAtUTC: clock.now(),
        senderClockUnixMs: watchClockMs
    )
    let proposalData = try WatchControlCommand.proposeLink(watchProposal).encoded()

    let replyReceived = OSAllocatedUnfairLock<WatchControlReply?>(initialState: nil)
    transport.emit(.receivedMessage([ConnectivityKeys.controlMessageKey: proposalData]) { response in
        if let raw = response[ConnectivityKeys.controlMessageKey],
           let decoded = try? WatchControlReply.decode(raw) {
            replyReceived.withLock { $0 = decoded }
        }
    })

    let proposalVisible = await waitUntil {
        await adapter.currentLinkSnapshot().pendingWatchProposal == watchProposal
    }
    #expect(proposalVisible)
    #expect(await adapter.currentLinkSnapshot().linkedSessionID == nil)
    #expect(replyReceived.withLock { $0?.ok } == true)
    #expect(await adapter.clockOffsetMs() == 250)

    // 用户显式确认后才建立 linkedSessionID。
    let confirmReply = try await adapter.confirmWatchProposal(watchProposal)
    #expect(confirmReply.ok)
    let linkedSnap = await adapter.currentLinkSnapshot()
    #expect(linkedSnap.linkedSessionID == sessionA)
    #expect(linkedSnap.pendingWatchProposal == nil)

    // 错误 sessionID 依然被拒绝。
    await #expect(throws: TrainingFailure.invalidInput) {
        try await adapter.enqueueSetConfirmed(savedSet, sessionID: sessionB, elapsedMs: 3_000)
    }

    // 正确 sessionID 正常入队。
    try await adapter.enqueueSetConfirmed(savedSet, sessionID: sessionA, elapsedMs: 4_000)
    #expect(await adapter.currentLinkSnapshot().pendingEventCount == 1)
}

// MARK: - 3. Reliable Delivery, Coalescing, Lost Ack Retry, Atomic Prune & Monotonic Sequence

@Test func reliableDeliveryCoalescesRetriesWithIdenticalEventIDPrunesOnAckAndPreservesSequence() async throws {
    let folder = makeTempFolder()
    defer { try? FileManager.default.removeItem(at: folder) }

    let clock = TestClock()
    let transport = MockPhoneWatchTransport()
    installAutoConfirmResponder(on: transport)

    let adapter = PhoneConnectivityAdapter(
        outboxStore: PhoneOutboxStore(folder: folder),
        transport: transport,
        launcher: MockWatchAppLauncher(),
        clock: { clock.now() }
    )
    await adapter.activate()

    let sessionID = UUID()
    let linkReply = try await adapter.proposeSessionLink(sessionID)
    #expect(linkReply.ok)

    // 1. Enqueue setConfirmed -> dispatched once via transferUserInfo.
    let set1 = makeSavedSet(reps: 10, revision: 1)
    try await adapter.enqueueSetConfirmed(set1, sessionID: sessionID, elapsedMs: 15_000)
    #expect(transport.transferredUserInfos.count == 1)

    let firstRaw = try #require(transport.transferredUserInfos[0][ConnectivityKeys.eventUserInfoKey])
    let firstEnvelope = try SyncEnvelope.decode(firstRaw, expectedSessionID: sessionID)
    #expect(firstEnvelope.sequence == 1)
    #expect(firstEnvelope.kind == .setConfirmed)

    // 2. Duplicate pump & reachability change coalesce via outstandingEventIDs -> no duplicate transfer.
    await adapter.pumpOutbox()
    transport.emit(.reachabilityChanged(true))
    try await Task.sleep(for: .milliseconds(30))
    #expect(transport.transferredUserInfos.count == 1)

    // 3. Simulate transfer completion with LOST ack -> backoff prevents immediate spam,
    //    then after backoff window elapses it re-dispatches with IDENTICAL eventID, sequence & bytes!
    transport.clearOutstanding(firstEnvelope.eventID)
    transport.emit(.finishedUserInfoTransfer(eventID: firstEnvelope.eventID, errorDescription: nil))
    try await Task.sleep(for: .milliseconds(30))

    // Backoff (2s) not yet elapsed -> must NOT re-dispatch immediately.
    await adapter.pumpOutbox()
    #expect(transport.transferredUserInfos.count == 1)

    // Advance clock past 2s backoff -> re-dispatch exact same eventID & sequence!
    clock.advance(by: 3.0)
    await adapter.pumpOutbox()
    #expect(transport.transferredUserInfos.count == 2)

    let retryRaw = try #require(transport.transferredUserInfos[1][ConnectivityKeys.eventUserInfoKey])
    let retryEnvelope = try SyncEnvelope.decode(retryRaw, expectedSessionID: sessionID)
    #expect(retryEnvelope.eventID == firstEnvelope.eventID)
    #expect(retryEnvelope.sequence == firstEnvelope.sequence)
    #expect(retryRaw == firstRaw)

    // 4. Unknown future schema/kind arrives -> sets requiresUpgrade = true without dropping pending event!
    let futureSchemaData = Data(#"{"schema":2,"kind":"ack"}"#.utf8)
    transport.emit(.receivedUserInfo([ConnectivityKeys.eventUserInfoKey: futureSchemaData]))
    let flaggedUpgrade = await waitUntil {
        await adapter.currentLinkSnapshot().requiresUpgrade
    }
    #expect(flaggedUpgrade)
    #expect(await adapter.currentLinkSnapshot().pendingEventCount == 1)

    // 5. Watch sends valid ack -> atomically prunes outbox in memory & on disk!
    let ackData = try makeAckData(for: firstEnvelope.eventID, sessionID: sessionID, now: clock.now())
    transport.emit(.receivedUserInfo([ConnectivityKeys.eventUserInfoKey: ackData]))
    let pruned = await waitUntil {
        await adapter.currentLinkSnapshot().pendingEventCount == 0
    }
    #expect(pruned)

    // Verify persistence across adapter recreation.
    let reloadedOutbox = try await PhoneOutboxStore(folder: folder).load()
    #expect(reloadedOutbox.pending.isEmpty)
    #expect(reloadedOutbox.linkedSessionID == sessionID)

    // 6. Enqueue setDeleted then another setConfirmed -> strictly monotonic sequences (2, 3)!
    try await adapter.enqueueSetDeleted(setID: set1.draft.setID, revision: 2, sessionID: sessionID, elapsedMs: 25_000)
    let set2 = makeSavedSet(reps: 12, revision: 1)
    try await adapter.enqueueSetConfirmed(set2, sessionID: sessionID, elapsedMs: 45_000)

    #expect(transport.transferredUserInfos.count == 4)
    let seq2Raw = try #require(transport.transferredUserInfos[2][ConnectivityKeys.eventUserInfoKey])
    let seq3Raw = try #require(transport.transferredUserInfos[3][ConnectivityKeys.eventUserInfoKey])
    let env2 = try SyncEnvelope.decode(seq2Raw, expectedSessionID: sessionID)
    let env3 = try SyncEnvelope.decode(seq3Raw, expectedSessionID: sessionID)
    #expect(env2.kind == .setDeleted)
    #expect(env2.sequence == 2)
    #expect(env3.kind == .setConfirmed)
    #expect(env3.sequence == 3)
}

// MARK: - 4. Backlog Threshold Guard

@Test func backlogThresholdBlocksNewLinkedSessionWhileAllowingCurrentSessionEditsAndDeletes() async throws {
    let folder = makeTempFolder()
    defer { try? FileManager.default.removeItem(at: folder) }

    let clock = TestClock()
    let transport = MockPhoneWatchTransport()
    installAutoConfirmResponder(on: transport)

    let adapter = PhoneConnectivityAdapter(
        outboxStore: PhoneOutboxStore(folder: folder),
        transport: transport,
        launcher: MockWatchAppLauncher(),
        clock: { clock.now() }
    )
    await adapter.activate()

    let sessionA = UUID()
    let sessionB = UUID()
    _ = try await adapter.proposeSessionLink(sessionA)

    // 积压 32 条未回执事件（超过默认 20 与 32 预警线）。
    var lastSet = makeSavedSet(reps: 8, revision: 1)
    for index in 1...32 {
        let current = makeSavedSet(reps: 8, revision: 1)
        lastSet = current
        try await adapter.enqueueSetConfirmed(current, sessionID: sessionA, elapsedMs: Int64(index * 1_000))
    }

    let backloggedSnap = await adapter.currentLinkSnapshot()
    #expect(backloggedSnap.pendingEventCount == 32)
    #expect(backloggedSnap.isBacklogged)
    // 并发在途上限受 maxInFlight == 4 约束。
    #expect(transport.transferredUserInfos.count == 4)

    // 积压期间禁止发起或确认新的联动会话！
    await #expect(throws: TrainingFailure.unavailable) {
        _ = try await adapter.proposeSessionLink(sessionB)
    }
    let proposalB = SessionHandshake(
        sessionID: sessionB,
        initiator: .watch,
        issuedAtUTC: clock.now(),
        senderClockUnixMs: Int64((clock.now().timeIntervalSince1970 * 1000.0).rounded())
    )
    await #expect(throws: TrainingFailure.unavailable) {
        _ = try await adapter.confirmWatchProposal(proposalB)
    }

    // 但当前已关联会话的改数（revision 2）与删除（revision 3）仍保持可用！
    let edited = SavedSet(draft: lastSet.draft, confirmedReps: 9, revision: 2, restUntil: nil)
    try await adapter.enqueueSetConfirmed(edited, sessionID: sessionA, elapsedMs: 33_000)
    try await adapter.enqueueSetDeleted(setID: lastSet.draft.setID, revision: 3, sessionID: sessionA, elapsedMs: 34_000)

    #expect(await adapter.currentLinkSnapshot().pendingEventCount == 34)
    #expect(await adapter.currentLinkSnapshot().linkedSessionID == sessionA)
}

// MARK: - 5. 5 s Timeout RPC Guard

@Test func sendWatchCommandTimesOutCleanlyWithoutHangingAndRejectsUnreachable() async throws {
    let folder = makeTempFolder()
    defer { try? FileManager.default.removeItem(at: folder) }

    let transport = MockPhoneWatchTransport()
    // 故意不回复任何消息，模拟 WCSession sendMessage 挂死。
    transport.configure { state in
        state.messageResponder = { _, _, _ in }
    }

    let adapter = PhoneConnectivityAdapter(
        outboxStore: PhoneOutboxStore(folder: folder),
        transport: transport,
        launcher: MockWatchAppLauncher()
    )
    await adapter.activate()

    let start = ContinuousClock.now
    await #expect(throws: TrainingFailure.interrupted) {
        _ = try await adapter.sendWatchCommand(.status, timeoutSeconds: 0.05)
    }
    let elapsed = ContinuousClock.now - start
    #expect(elapsed < .seconds(1))

    // 不可达时直接抛 .unavailable，不再尝试 sendMessage。
    let sentBeforeUnreachable = transport.sentMessages.count
    transport.configure { $0.isReachable = false }
    await #expect(throws: TrainingFailure.unavailable) {
        _ = try await adapter.sendWatchCommand(.pause, timeoutSeconds: 0.05)
    }
    #expect(transport.sentMessages.count == sentBeforeUnreachable)
}

// MARK: - 6. Application Context Mirror

@Test func applicationContextHydratesAndUpdatesWatchMirrorImmediately() async throws {
    let folder = makeTempFolder()
    defer { try? FileManager.default.removeItem(at: folder) }

    let sessionID = UUID()
    let now = Date(timeIntervalSince1970: 1_797_580_800)
    let initialMirror = WatchContextSnapshot(
        sessionID: sessionID,
        phaseRaw: "running",
        elapsedMs: 12_000,
        isPaused: false,
        heartRateBPM: 128,
        activeKcal: 42.5,
        wearSide: .left,
        requestedTelemetryHz: 50,
        actualTelemetryHz: 49.8,
        updatedAtUTC: now
    )

    let transport = MockPhoneWatchTransport()
    transport.configure { state in
        state.latestContext = [ConnectivityKeys.contextMirrorKey: try! initialMirror.encoded()]
    }

    let adapter = PhoneConnectivityAdapter(
        outboxStore: PhoneOutboxStore(folder: folder),
        transport: transport,
        launcher: MockWatchAppLauncher()
    )
    await adapter.activate()

    // 激活后立即可见上次缓存的上下文镜像。
    #expect(await adapter.currentLinkSnapshot().watchMirror == initialMirror)

    // 收到新 updateApplicationContext 实时更新镜像，不改动出站队列。
    let updatedMirror = WatchContextSnapshot(
        sessionID: sessionID,
        phaseRaw: "paused",
        elapsedMs: 45_000,
        isPaused: true,
        heartRateBPM: 118,
        activeKcal: 65.0,
        wearSide: .left,
        requestedTelemetryHz: 50,
        actualTelemetryHz: nil,
        updatedAtUTC: now.addingTimeInterval(33)
    )
    transport.emit(.receivedApplicationContext([
        ConnectivityKeys.contextMirrorKey: try updatedMirror.encoded()
    ]))

    let updated = await waitUntil {
        await adapter.currentLinkSnapshot().watchMirror == updatedMirror
    }
    #expect(updated)
    #expect(await adapter.currentLinkSnapshot().pendingEventCount == 0)
}

// MARK: - 7. Foreground CPU Gating & 50 Hz LWM1 Telemetry Deduplication

@Test func foregroundGatingDropsBackgroundTelemetryAndDecodesDedupesWhenActive() async throws {
    let folder = makeTempFolder()
    defer { try? FileManager.default.removeItem(at: folder) }

    let transport = MockPhoneWatchTransport()
    let adapter = PhoneConnectivityAdapter(
        outboxStore: PhoneOutboxStore(folder: folder),
        transport: transport,
        launcher: MockWatchAppLauncher()
    )
    await adapter.activate()

    let stream = await adapter.telemetryStream()
    let collected = OSAllocatedUnfairLock<[WristTelemetryPacket]>(initialState: [])
    let collectorTask = Task {
        for await packet in stream {
            collected.withLock { $0.append(packet) }
        }
    }
    defer { collectorTask.cancel() }

    let sessionID = UUID()
    let packet1 = makeTelemetryPacket(sessionID: sessionID, sequence: 1, startMonotonicMs: 0, angularRateDegPerSec: 100)
    let packet2 = makeTelemetryPacket(sessionID: sessionID, sequence: 2, startMonotonicMs: 200, angularRateDegPerSec: 150)
    let packet3 = makeTelemetryPacket(sessionID: sessionID, sequence: 3, startMonotonicMs: 400, angularRateDegPerSec: 200)

    let raw1 = try packet1.encoded()
    let raw2 = try packet2.encoded()
    let raw3 = try packet3.encoded()
    #expect(raw1.count == WristTelemetryPacket.wireByteCount)

    // 后台状态（isForegroundActive == false）：直接丢弃，不发流、不改动环形缓冲！
    await adapter.setForegroundActive(false)
    transport.emit(.receivedMessageData(raw1))
    try await Task.sleep(for: .milliseconds(50))

    #expect(collected.withLock { $0.isEmpty })
    #expect(await adapter.currentLinkSnapshot().telemetrySummary.sampleCount == 0)
    #expect(await adapter.currentLinkSnapshot().telemetrySummary.actualRateHz == nil)

    // 前台激活：解码、按 sequence 去重、更新 telemetrySummary 并发射至 telemetryStream！
    await adapter.setForegroundActive(true)
    transport.emit(.receivedMessageData(raw1))
    // 重复发送相同序号 packet1，应被去重。
    transport.emit(.receivedMessageData(raw1))
    // 发送下一包 packet2，应正常接收。
    transport.emit(.receivedMessageData(raw2))

    let receivedTwo = await waitUntil {
        collected.withLock { $0.count == 2 }
    }
    #expect(receivedTwo)

    let packets = collected.withLock { $0 }
    #expect(packets.map(\.sequence) == [1, 2])

    let summary = await adapter.currentLinkSnapshot().telemetrySummary
    #expect(summary.sampleCount == 20)
    #expect(summary.actualRateHz != nil)
    #expect(abs((summary.actualRateHz ?? 0) - 50.0) < 0.5)
    #expect(abs((summary.peakAngularVelocityDegPerSec ?? 0) - 150.0) < 0.5)

    // 切回后台后再次注入 packet3：必须被丢弃！
    await adapter.setForegroundActive(false)
    transport.emit(.receivedMessageData(raw3))
    try await Task.sleep(for: .milliseconds(50))

    #expect(collected.withLock { $0.count == 2 })
    #expect(await adapter.currentLinkSnapshot().telemetrySummary.sampleCount == 20)
}

// MARK: - 8. HealthKit Watch App Launch & Error Mapping

@Test func launchWatchStrengthWorkoutInvokesLauncherAndMapsErrors() async throws {
    let folder = makeTempFolder()
    defer { try? FileManager.default.removeItem(at: folder) }

    let transport = MockPhoneWatchTransport()
    let launcher = MockWatchAppLauncher()
    let adapter = PhoneConnectivityAdapter(
        outboxStore: PhoneOutboxStore(folder: folder),
        transport: transport,
        launcher: launcher
    )
    await adapter.activate()

    // 配对且已装表端：正常唤起。
    try await adapter.launchWatchStrengthWorkout()
    #expect(launcher.launchCount == 1)

    // 未配对或未装表端：直接报 .unavailable，不调用 HealthKit launcher。
    transport.configure { $0.isWatchAppInstalled = false }
    await #expect(throws: TrainingFailure.unavailable) {
        try await adapter.launchWatchStrengthWorkout()
    }
    #expect(launcher.launchCount == 1)

    // 恢复安装状态，验证 launcher 错误透传与错误文案更新。
    transport.configure { $0.isWatchAppInstalled = true }
    launcher.setError(.denied)
    await #expect(throws: TrainingFailure.denied) {
        try await adapter.launchWatchStrengthWorkout()
    }
    #expect(launcher.launchCount == 2)
    #expect(await adapter.currentLinkSnapshot().lastErrorMessage != nil)

    // 验证 HealthKitWatchAppLauncher 错误映射表。
    #expect(HealthKitWatchAppLauncher.mapError(HKError(.errorAuthorizationDenied)) == .denied)
    #expect(HealthKitWatchAppLauncher.mapError(HKError(.errorHealthDataUnavailable)) == .unavailable)
    #expect(HealthKitWatchAppLauncher.mapError(URLError(.timedOut)) == .interrupted)
}

// MARK: - 9. Unsolicited ConfirmLink Protection (P1-5)

private func sendIncomingControlCommand(
    _ command: WatchControlCommand,
    via transport: MockPhoneWatchTransport
) async throws -> WatchControlReply {
    let encoded = try command.encoded()
    let replyBox = OSAllocatedUnfairLock<WatchControlReply?>(initialState: nil)
    transport.emit(.receivedMessage([ConnectivityKeys.controlMessageKey: encoded]) { response in
        if let raw = response[ConnectivityKeys.controlMessageKey],
           let decoded = try? WatchControlReply.decode(raw) {
            replyBox.withLock { $0 = decoded }
        }
    })
    let received = await waitUntil {
        replyBox.withLock { $0 != nil }
    }
    #expect(received)
    return try #require(replyBox.withLock { $0 })
}

@Test func unsolicitedConfirmLinkIsRejectedWhileMatchingOutgoingProposalSucceeds() async throws {
    let folder = makeTempFolder()
    defer { try? FileManager.default.removeItem(at: folder) }

    let clock = TestClock()
    let transport = MockPhoneWatchTransport()
    let rejectProposalFlag = OSAllocatedUnfairLock(initialState: false)
    transport.configure { state in
        state.messageResponder = { message, replyHandler, _ in
            guard let raw = message[ConnectivityKeys.controlMessageKey],
                  let command = try? WatchControlCommand.decode(raw) else {
                return
            }
            let reply: WatchControlReply
            switch command {
            case .proposeLink:
                if rejectProposalFlag.withLock({ $0 }) {
                    reply = WatchControlReply(
                        ok: false,
                        sessionID: nil,
                        phaseRaw: "idle",
                        elapsedMs: 0,
                        isPaused: false,
                        linkedSessionID: nil,
                        errorCode: "rejected",
                        repliedAtUnixMs: 1_797_580_800_000
                    )
                } else {
                    // 模拟表端收到提议后进入待用户点击确认状态（linkedSessionID == nil）。
                    reply = WatchControlReply(
                        ok: true,
                        sessionID: nil,
                        phaseRaw: "running",
                        elapsedMs: 1_000,
                        isPaused: false,
                        linkedSessionID: nil,
                        repliedAtUnixMs: 1_797_580_800_000
                    )
                }
            default:
                reply = WatchControlReply(
                    ok: true,
                    sessionID: nil,
                    phaseRaw: "idle",
                    elapsedMs: 0,
                    isPaused: false,
                    linkedSessionID: nil,
                    repliedAtUnixMs: 1_797_580_800_000
                )
            }
            if let data = try? reply.encoded() {
                replyHandler([ConnectivityKeys.controlMessageKey: data])
            }
        }
    }

    let adapter = PhoneConnectivityAdapter(
        outboxStore: PhoneOutboxStore(folder: folder),
        transport: transport,
        launcher: MockWatchAppLauncher(),
        clock: { clock.now() }
    )
    await adapter.activate()

    let sessionA = UUID()
    let sessionB = UUID()
    let sessionC = UUID()
    let unsolicitedSession = UUID()
    let nowUnixMs = Int64((clock.now().timeIntervalSince1970 * 1000.0).rounded())

    // 1. 手机未发起提议时，表端直接发来 .confirmLink 必须被拒绝，且不得建立关联。
    let unsolicitedHandshake = SessionHandshake(
        protocolVersion: 1,
        sessionID: sessionA,
        initiator: .watch,
        issuedAtUTC: clock.now(),
        senderClockUnixMs: nowUnixMs
    )
    let unsolicitedReply = try await sendIncomingControlCommand(.confirmLink(unsolicitedHandshake), via: transport)
    #expect(!unsolicitedReply.ok)
    #expect(unsolicitedReply.errorCode == "unsolicitedLink")
    #expect(unsolicitedReply.linkedSessionID == nil)
    #expect(await adapter.currentLinkSnapshot().linkedSessionID == nil)

    // 2. 手机发起 proposeSessionLink(sessionA)，表端挂起等待点击（linkedSessionID == nil）。
    let proposeAReply = try await adapter.proposeSessionLink(sessionA)
    #expect(proposeAReply.ok)
    #expect(proposeAReply.linkedSessionID == nil)
    #expect(await adapter.currentLinkSnapshot().linkedSessionID == nil)

    // 2a. 表端回发不匹配 sessionID 的 .confirmLink 仍被拒绝。
    let wrongHandshake = SessionHandshake(
        protocolVersion: 1,
        sessionID: unsolicitedSession,
        initiator: .watch,
        issuedAtUTC: clock.now(),
        senderClockUnixMs: nowUnixMs
    )
    let wrongReply = try await sendIncomingControlCommand(.confirmLink(wrongHandshake), via: transport)
    #expect(!wrongReply.ok)
    #expect(wrongReply.errorCode == "unsolicitedLink")
    #expect(await adapter.currentLinkSnapshot().linkedSessionID == nil)

    // 2b. 表端回发匹配 sessionA 的 .confirmLink 应成功并建立关联。
    let matchingReply = try await sendIncomingControlCommand(.confirmLink(unsolicitedHandshake), via: transport)
    #expect(matchingReply.ok)
    #expect(matchingReply.errorCode == nil)
    #expect(matchingReply.linkedSessionID == sessionA)
    #expect(await adapter.currentLinkSnapshot().linkedSessionID == sessionA)

    // 3. 已关联 sessionA 后，陌生会话的 .confirmLink 依然被拒绝且不改写当前关联。
    let hijackedReply = try await sendIncomingControlCommand(.confirmLink(wrongHandshake), via: transport)
    #expect(!hijackedReply.ok)
    #expect(hijackedReply.errorCode == "unsolicitedLink")
    #expect(await adapter.currentLinkSnapshot().linkedSessionID == sessionA)

    // 4. 发起 sessionB 提议后主动 unlinkSession()，原先待确认提议失效。
    let proposeBReply = try await adapter.proposeSessionLink(sessionB)
    #expect(proposeBReply.ok)
    await adapter.unlinkSession()
    let handshakeB = SessionHandshake(
        protocolVersion: 1,
        sessionID: sessionB,
        initiator: .watch,
        issuedAtUTC: clock.now(),
        senderClockUnixMs: nowUnixMs
    )
    let afterUnlinkReply = try await sendIncomingControlCommand(.confirmLink(handshakeB), via: transport)
    #expect(!afterUnlinkReply.ok)
    #expect(afterUnlinkReply.errorCode == "unsolicitedLink")
    #expect(await adapter.currentLinkSnapshot().linkedSessionID == nil)

    // 5. proposeSessionLink(sessionC) 被表端拒绝后，后续 .confirmLink(sessionC) 必须被拒绝。
    rejectProposalFlag.withLock { $0 = true }
    let proposeCReply = try await adapter.proposeSessionLink(sessionC)
    #expect(!proposeCReply.ok)
    let handshakeC = SessionHandshake(
        protocolVersion: 1,
        sessionID: sessionC,
        initiator: .watch,
        issuedAtUTC: clock.now(),
        senderClockUnixMs: nowUnixMs
    )
    let afterRejectReply = try await sendIncomingControlCommand(.confirmLink(handshakeC), via: transport)
    #expect(!afterRejectReply.ok)
    #expect(afterRejectReply.errorCode == "unsolicitedLink")
    #expect(await adapter.currentLinkSnapshot().linkedSessionID == nil)
}

// MARK: - 10. Immediate Foreground Gate & Rapid ScenePhase Ordering Guard (P2-20)

@Test func updateForegroundGateImmediatelyBlocksTelemetryBeforeActorTaskAndResistsStaleOrder() async throws {
    let folder = makeTempFolder()
    defer { try? FileManager.default.removeItem(at: folder) }

    let transport = MockPhoneWatchTransport()
    let adapter = PhoneConnectivityAdapter(
        outboxStore: PhoneOutboxStore(folder: folder),
        transport: transport,
        launcher: MockWatchAppLauncher()
    )
    await adapter.activate()

    let stream = await adapter.telemetryStream()
    let collected = OSAllocatedUnfairLock<[WristTelemetryPacket]>(initialState: [])
    let collectorTask = Task {
        for await packet in stream {
            collected.withLock { $0.append(packet) }
        }
    }
    defer { collectorTask.cancel() }

    let sessionID = UUID()
    let raw1 = try makeTelemetryPacket(sessionID: sessionID, sequence: 1, startMonotonicMs: 0).encoded()
    let raw2 = try makeTelemetryPacket(sessionID: sessionID, sequence: 2, startMonotonicMs: 200).encoded()
    let raw3 = try makeTelemetryPacket(sessionID: sessionID, sequence: 3, startMonotonicMs: 400).encoded()
    let raw4 = try makeTelemetryPacket(sessionID: sessionID, sequence: 4, startMonotonicMs: 600).encoded()

    // 前台先正常接收 packet1。
    await adapter.setForegroundActive(true)
    transport.emit(.receivedMessageData(raw1))
    let receivedFirst = await waitUntil {
        collected.withLock { $0.count == 1 }
    }
    #expect(receivedFirst)

    // 同步关闭前景门控（不等待任何 Actor Task）：立即拦截 packet2。
    adapter.updateForegroundGateImmediately(false)
    transport.emit(.receivedMessageData(raw2))
    try await Task.sleep(for: .milliseconds(50))
    #expect(collected.withLock { $0.map(\.sequence) } == [1])
    #expect(await adapter.currentLinkSnapshot().telemetrySummary.sampleCount == 10)

    // 模拟快速 .active -> .background 切换下旧 Task 乱序晚到，绝不能把门控改回 true。
    let staleActiveGeneration = adapter.updateForegroundGateImmediately(true)
    let latestBackgroundGeneration = adapter.updateForegroundGateImmediately(false)

    await adapter.setForegroundActive(true, generation: staleActiveGeneration)
    transport.emit(.receivedMessageData(raw3))
    try await Task.sleep(for: .milliseconds(50))
    #expect(collected.withLock { $0.map(\.sequence) } == [1])

    await adapter.setForegroundActive(false, generation: latestBackgroundGeneration)
    transport.emit(.receivedMessageData(raw4))
    try await Task.sleep(for: .milliseconds(50))
    #expect(collected.withLock { $0.map(\.sequence) } == [1])

    // 再次合法切回前台，后续包恢复正常接收。
    let resumedGeneration = adapter.updateForegroundGateImmediately(true)
    await adapter.setForegroundActive(true, generation: resumedGeneration)
    transport.emit(.receivedMessageData(raw4))
    let receivedResumed = await waitUntil {
        collected.withLock { $0.count == 2 }
    }
    #expect(receivedResumed)
    #expect(collected.withLock { $0.map(\.sequence) } == [1, 4])
}

// MARK: - 11. Saturated Outbox Retry Loop Fix (P1-6)

@Test func saturatedOutboxWithAlreadyDueRetryDoesNotBusySpinAndDispatchesOnAck() async throws {
    let folder = makeTempFolder()
    defer { try? FileManager.default.removeItem(at: folder) }

    let clock = TestClock()
    let transport = MockPhoneWatchTransport()
    installAutoConfirmResponder(on: transport)

    let adapter = PhoneConnectivityAdapter(
        outboxStore: PhoneOutboxStore(folder: folder),
        transport: transport,
        launcher: MockWatchAppLauncher(),
        clock: { clock.now() }
    )
    await adapter.activate()

    let sessionID = UUID()
    _ = try await adapter.proposeSessionLink(sessionID)

    // 入队 5 条事件：受 maxInFlight == 4 限制，前 4 条立即派发，第 5 条排队等待。
    for index in 1...5 {
        let savedSet = makeSavedSet(reps: 8, revision: 1)
        try await adapter.enqueueSetConfirmed(savedSet, sessionID: sessionID, elapsedMs: Int64(index * 1_000))
    }
    #expect(transport.transferredUserInfos.count == 4)

    let raw1 = try #require(transport.transferredUserInfos[0][ConnectivityKeys.eventUserInfoKey])
    let raw2 = try #require(transport.transferredUserInfos[1][ConnectivityKeys.eventUserInfoKey])
    let env1 = try SyncEnvelope.decode(raw1, expectedSessionID: sessionID)
    let env2 = try SyncEnvelope.decode(raw2, expectedSessionID: sessionID)

    // 第 1 条传输结束但丢回执：退避 2 s 退出在途，腾出的槽位立刻派发第 5 条，队列重新满载（4 在途）。
    transport.clearOutstanding(env1.eventID)
    transport.emit(.finishedUserInfoTransfer(eventID: env1.eventID, errorDescription: nil))
    let fifthDispatched = await waitUntil {
        transport.transferredUserInfos.count == 5
    }
    #expect(fifthDispatched)

    let raw5 = try #require(transport.transferredUserInfos[4][ConnectivityKeys.eventUserInfoKey])
    let env5 = try SyncEnvelope.decode(raw5, expectedSessionID: sessionID)
    #expect(env5.sequence == 5)
    #expect(await adapter.hasScheduledRetryTask())

    // 时钟推进越过 env1 的 2 s 退避时刻，但 4 个在途槽位全部被占满（饱和状态）。
    clock.advance(by: 3.0)
    await adapter.pumpOutbox()

    // 饱和状态下已到期项不得安排 50 ms 忙等定时器，也不得重复派发。
    #expect(transport.transferredUserInfos.count == 5)
    #expect(await adapter.hasScheduledRetryTask() == false)

    try await Task.sleep(for: .milliseconds(120))
    #expect(transport.transferredUserInfos.count == 5)
    #expect(await adapter.hasScheduledRetryTask() == false)

    // 收到 env2 回执释放 1 个槽位后，已到期的 env1 立即被重新派发，且 eventID 与序号保持不变。
    transport.clearOutstanding(env2.eventID)
    let ackForEnv2 = try makeAckData(for: env2.eventID, sessionID: sessionID, sequence: 1, now: clock.now())
    transport.emit(.receivedUserInfo([ConnectivityKeys.eventUserInfoKey: ackForEnv2]))

    let retried = await waitUntil {
        transport.transferredUserInfos.count == 6
    }
    #expect(retried)

    let retriedRaw = try #require(transport.transferredUserInfos[5][ConnectivityKeys.eventUserInfoKey])
    let retriedEnv = try SyncEnvelope.decode(retriedRaw, expectedSessionID: sessionID)
    #expect(retriedEnv.eventID == env1.eventID)
    #expect(retriedEnv.sequence == env1.sequence)
    #expect(await adapter.currentLinkSnapshot().pendingEventCount == 4)
}

// MARK: - 12. Cardio Watch App Launch (Wave 2B)

@Test func launchWatchWorkoutSupportsStrengthWalkingAndRunning() async throws {
    let folder = makeTempFolder()
    defer { try? FileManager.default.removeItem(at: folder) }

    let transport = MockPhoneWatchTransport()
    let launcher = MockWatchAppLauncher()
    let adapter = PhoneConnectivityAdapter(
        outboxStore: PhoneOutboxStore(folder: folder),
        transport: transport,
        launcher: launcher
    )
    await adapter.activate()

    // 未在前台的手表也能通过 HealthKit 唤起。
    transport.configure { $0.isReachable = false }
    // 依次冷启动力量、步行与跑步会话，精确透传活动类型。
    let strength = await PhoneWorkoutMode.training.send(to: adapter)
    #expect(strength.contains("力量训练"))
    try await adapter.launchWatchWorkout(kind: .walking)
    let run = await PhoneWorkoutMode.running.send(to: adapter)
    #expect(run.contains("跑步"))
    try await adapter.launchWatchStrengthWorkout()

    #expect(launcher.launchedKinds == [.strength, .walking, .running, .strength])
    #expect(launcher.launchCount == 4)

    // 校验 HealthKitWatchAppLauncher 的 HKWorkoutConfiguration 活动与场地映射。
    let strengthConfig = HealthKitWatchAppLauncher.workoutConfiguration(for: .strength)
    #expect(strengthConfig.activityType == .traditionalStrengthTraining)
    #expect(strengthConfig.locationType == .indoor)

    let walkingConfig = HealthKitWatchAppLauncher.workoutConfiguration(for: .walking)
    #expect(walkingConfig.activityType == .walking)
    #expect(walkingConfig.locationType == .outdoor)

    let runningConfig = HealthKitWatchAppLauncher.workoutConfiguration(for: .running)
    #expect(runningConfig.activityType == .running)
    #expect(runningConfig.locationType == .outdoor)

    // 未安装表端应用时，有氧冷启动同样拒绝且不调用 launcher。
    transport.configure { $0.isWatchAppInstalled = false }
    await #expect(throws: TrainingFailure.unavailable) {
        try await adapter.launchWatchWorkout(kind: .running)
    }
    let missingApp = WatchConnectionState(isSupported: true, isActivated: true, isPaired: true,
                                          isWatchAppInstalled: false, isReachable: false)
    let guidance = await PhoneWorkoutMode.running.send(to: adapter, connection: missingApp)
    #expect(guidance.contains("我的手表"))
    #expect(guidance.contains("Lymma"))
    #expect(launcher.launchCount == 4)

    transport.configure { $0.isWatchAppInstalled = true }
    await adapter.shutdown()
    await #expect(throws: TrainingFailure.interrupted) {
        try await adapter.launchWatchWorkout(kind: .strength)
    }
    #expect(launcher.launchCount == 4)

    // 验证仅实现旧版 launchStrengthWorkout() 的遵循者通过默认扩展兼容 .strength，对有氧返回 .unavailable。
    let legacyLauncher = LegacyStrengthOnlyWatchAppLauncher()
    try await legacyLauncher.launchWorkout(kind: .strength)
    #expect(legacyLauncher.count == 1)
    await #expect(throws: TrainingFailure.unavailable) {
        try await legacyLauncher.launchWorkout(kind: .walking)
    }
    await #expect(throws: TrainingFailure.unavailable) {
        try await legacyLauncher.launchWorkout(kind: .running)
    }
}

// MARK: - 13. Isolated lymmaSegment Motion Candidate Receiver (Wave 2B)

private func makeMotionSegmentSummary(
    eventID: UUID = UUID(),
    sessionID: UUID = UUID(),
    exerciseID: String = SupportedWatchCandidateExercise.dumbbell_bicep_curl.rawValue,
    candidateReps: Int = 8,
    startedElapsedMs: Int64 = 10_000,
    endedElapsedMs: Int64 = 32_000,
    recordedAtUTC: Date = Date(timeIntervalSince1970: 1_797_580_800)
) -> MotionSegmentSummary {
    MotionSegmentSummary(
        eventID: eventID,
        sessionID: sessionID,
        exerciseID: exerciseID,
        wearSide: .left,
        startedElapsedMs: startedElapsedMs,
        endedElapsedMs: endedElapsedMs,
        validSampleRatio: 0.98,
        candidateReps: candidateReps,
        peakAngularVelocityDegPerSec: 145.0,
        meanTempoSeconds: 2.4,
        hasGaps: false,
        recordedAtUTC: recordedAtUTC
    )
}

@Test func signOutStopsWatchDeliveryAndNewSessionIgnoresStaleContextAndCandidates() async throws {
    let folder = makeTempFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let issued = Date(timeIntervalSince1970: 1_797_580_800)
    let old = issued.addingTimeInterval(-60)
    let transport = MockPhoneWatchTransport()
    let mirror = WatchContextSnapshot(sessionID: UUID(), phaseRaw: "running",
                                      elapsedMs: 3000, isPaused: false, updatedAtUTC: old)
    let cached = try mirror.encoded()
    transport.configure { $0.latestContext = [ConnectivityKeys.contextMirrorKey: cached] }
    let adapter = PhoneConnectivityAdapter(outboxStore: PhoneOutboxStore(folder: folder),
                                            transport: transport, launcher: MockWatchAppLauncher(),
                                            sessionIssued: issued)
    await adapter.activate()
    #expect(await adapter.currentLinkSnapshot().watchMirror == nil)
    let fresh = makeMotionSegmentSummary(recordedAtUTC: issued.addingTimeInterval(40))
    transport.emit(.receivedSegmentData(try makeMotionSegmentSummary(recordedAtUTC: old).encoded()))
    transport.emit(.receivedSegmentData(try fresh.encoded()))
    #expect(await waitUntil { await adapter.currentLinkSnapshot().candidateSegments == [fresh] })
    await adapter.shutdown()
    await adapter.activate()
    #expect(!transport.isActivated)
    #expect(transport.activateCallCount == 1)
    #expect(await adapter.hasScheduledRetryTask() == false)
}

@Test func receivedMotionSegmentDeduplicatesByEventIDAndStaysIsolatedFromOutbox() async throws {
    let folder = makeTempFolder()
    defer { try? FileManager.default.removeItem(at: folder) }

    let now = Date(timeIntervalSince1970: 1_797_580_800)
    let transport = MockPhoneWatchTransport()
    let adapter = PhoneConnectivityAdapter(
        outboxStore: PhoneOutboxStore(folder: folder),
        transport: transport,
        launcher: MockWatchAppLauncher(),
        clock: { now }
    )
    await adapter.activate()

    let standaloneSessionID = UUID()
    let segment1 = makeMotionSegmentSummary(
        sessionID: standaloneSessionID,
        exerciseID: SupportedWatchCandidateExercise.dumbbell_bicep_curl.rawValue,
        candidateReps: 10,
        recordedAtUTC: now
    )
    let segment2 = makeMotionSegmentSummary(
        sessionID: standaloneSessionID,
        exerciseID: SupportedWatchCandidateExercise.dumbbell_lateral_raise.rawValue,
        candidateReps: 12,
        startedElapsedMs: 90_000,
        endedElapsedMs: 118_000,
        recordedAtUTC: now.addingTimeInterval(90)
    )

    let raw1 = try segment1.encoded()
    let raw2 = try segment2.encoded()

    // 验证 SystemPhoneWatchTransport 将 lymmaEvent 与 lymmaSegment 拆分至完全独立的传输事件。
    let ackData = try makeAckData(for: UUID(), sessionID: standaloneSessionID, now: now)
    let routedBoth = SystemPhoneWatchTransport.routeReceivedUserInfo([
        ConnectivityKeys.eventUserInfoKey: ackData,
        ConnectivityKeys.segmentUserInfoKey: raw1
    ])
    #expect(routedBoth.count == 2)
    if case .receivedUserInfo(let eventDict) = routedBoth[0] {
        #expect(eventDict[ConnectivityKeys.eventUserInfoKey] == ackData)
        #expect(eventDict[ConnectivityKeys.segmentUserInfoKey] == nil)
    } else {
        Issue.record("Expected first routed event to be .receivedUserInfo for lymmaEvent")
    }
    if case .receivedSegmentData(let routedSegment) = routedBoth[1] {
        #expect(routedSegment == raw1)
    } else {
        Issue.record("Expected second routed event to be .receivedSegmentData for lymmaSegment")
    }

    // 注入有效候选片段、重复 eventID、非法载荷以及第二条新片段。
    transport.emit(.receivedSegmentData(raw1))
    transport.emit(.receivedSegmentData(raw1))
    transport.emit(.receivedSegmentData(Data("invalid-segment-json".utf8)))
    transport.emit(.receivedSegmentData(Data(#"{"schema":99,"candidateReps":-1}"#.utf8)))
    transport.emit(.receivedSegmentData(raw2))

    let receivedTwo = await waitUntil {
        await adapter.currentLinkSnapshot().candidateSegments.count == 2
    }
    #expect(receivedTwo)

    let snap = await adapter.currentLinkSnapshot()
    #expect(snap.candidateSegments == [segment1, segment2])
    #expect(snap.pendingEventCount == 0)
    #expect(snap.linkedSessionID == nil)
    #expect(!snap.requiresUpgrade)
    #expect(snap.lastErrorMessage == nil)

    // 磁盘与内存出站队列均完全未受候选通道影响。
    let diskOutbox = try await PhoneOutboxStore(folder: folder).load()
    #expect(diskOutbox.pending.isEmpty)
    #expect(diskOutbox.linkedSessionID == nil)

    // 验证候选缓冲区有界（最多保留最新 100 条唯一片段），超出后淘汰最旧记录。
    var overflowSegments: [MotionSegmentSummary] = []
    for idx in 0..<105 {
        let seg = makeMotionSegmentSummary(
            sessionID: standaloneSessionID,
            candidateReps: idx + 1,
            startedElapsedMs: Int64(idx * 1_000),
            endedElapsedMs: Int64(idx * 1_000 + 500),
            recordedAtUTC: now.addingTimeInterval(TimeInterval(idx))
        )
        overflowSegments.append(seg)
        transport.emit(.receivedSegmentData(try seg.encoded()))
    }
    let lastExpectedID = try #require(overflowSegments.last?.eventID)
    let boundedSettled = await waitUntil {
        await adapter.currentLinkSnapshot().candidateSegments.last?.eventID == lastExpectedID
    }
    #expect(boundedSettled)
    let boundedSnap = await adapter.currentLinkSnapshot()
    #expect(boundedSnap.candidateSegments.count == 100)
    #expect(boundedSnap.candidateSegments.first?.eventID == overflowSegments[5].eventID)
    #expect(boundedSnap.candidateSegments.last?.eventID == lastExpectedID)
    #expect(boundedSnap.pendingEventCount == 0)
}

// MARK: - 14. Auxiliary LWR1 & mtrace File Receiver (Wave 2B)

@Test func receivedAuxiliaryFilesPopulateRouteAndMTraceLists() async throws {
    let folder = makeTempFolder()
    defer { try? FileManager.default.removeItem(at: folder) }

    let transport = MockPhoneWatchTransport()
    let adapter = PhoneConnectivityAdapter(
        outboxStore: PhoneOutboxStore(folder: folder),
        transport: transport,
        launcher: MockWatchAppLauncher()
    )
    await adapter.activate()

    let sessionID = UUID()
    let routeURL1 = folder.appending(path: "lwr1-\(sessionID.uuidString)-1.lwr1")
    let routeURL2 = folder.appending(path: "lwr1-unscoped-2.lwr1")
    let mtraceURL1 = folder.appending(path: "mtrace-\(sessionID.uuidString)-1.mtrace.jsonl")
    let unknownURL = folder.appending(path: "ignored.bin")

    // 依次注入路线文件、重复路线文件、mtrace 文件、重复 mtrace 文件与未知类型文件。
    transport.emit(.receivedAuxiliaryFile(url: routeURL1, kind: ConnectivityKeys.routeFileKind, sessionID: sessionID))
    transport.emit(.receivedAuxiliaryFile(url: routeURL1, kind: ConnectivityKeys.routeFileKind, sessionID: sessionID))
    transport.emit(.receivedAuxiliaryFile(url: mtraceURL1, kind: ConnectivityKeys.mtraceFileKind, sessionID: sessionID))
    transport.emit(.receivedAuxiliaryFile(url: mtraceURL1, kind: ConnectivityKeys.mtraceFileKind, sessionID: sessionID))
    transport.emit(.receivedAuxiliaryFile(url: unknownURL, kind: "unsupported", sessionID: sessionID))
    transport.emit(.receivedAuxiliaryFile(url: routeURL2, kind: ConnectivityKeys.routeFileKind, sessionID: nil))

    let populated = await waitUntil {
        let snap = await adapter.currentLinkSnapshot()
        return snap.receivedRouteFiles.count == 2 && snap.receivedMTraceFiles.count == 1
    }
    #expect(populated)

    let snap = await adapter.currentLinkSnapshot()
    #expect(snap.receivedRouteFiles == [routeURL1, routeURL2])
    #expect(snap.receivedMTraceFiles == [mtraceURL1])
    #expect(snap.pendingEventCount == 0)

    // 验证 SystemPhoneWatchTransport 同步移出临时文件、受保护落盘、排除备份及安全文件名规则。
    let stagingDir = folder.appending(path: "staging", directoryHint: .isDirectory)
    let receivedDir = folder.appending(path: "received", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: stagingDir, withIntermediateDirectories: true)

    let routePoints = [
        RouteTrackPoint(elapsedSeconds: 0, latitude: 31.2304, longitude: 121.4737, altitudeMeters: 12, horizontalAccuracyMeters: 5, speedMetersPerSecond: 2.5),
        RouteTrackPoint(elapsedSeconds: 5, latitude: 31.2306, longitude: 121.4739, altitudeMeters: 12, horizontalAccuracyMeters: 5, speedMetersPerSecond: 2.6)
    ]
    let encodedRoute = try RouteTrackCodec.encode(sessionID: sessionID, activityKind: .running, points: routePoints)
    let tempRouteSource = stagingDir.appending(path: "temp-route.tmp")
    try encodedRoute.write(to: tempRouteSource)

    let persistedRoute = try #require(
        SystemPhoneWatchTransport.persistReceivedAuxiliaryFile(
            from: tempRouteSource,
            metadata: [
                ConnectivityKeys.fileKindKey: ConnectivityKeys.routeFileKind,
                ConnectivityKeys.fileSessionIDKey: sessionID.uuidString
            ],
            into: receivedDir
        )
    )
    #expect(persistedRoute.kind == ConnectivityKeys.routeFileKind)
    #expect(persistedRoute.sessionID == sessionID)
    #expect(persistedRoute.url.lastPathComponent.hasPrefix("lwr1-\(sessionID.uuidString)-"))
    #expect(persistedRoute.url.lastPathComponent.hasSuffix(".lwr1"))
    #expect(!FileManager.default.fileExists(atPath: tempRouteSource.path))
    #expect(FileManager.default.fileExists(atPath: persistedRoute.url.path))

    let decodedRoute = try RouteTrackCodec.decode(try Data(contentsOf: persistedRoute.url))
    #expect(decodedRoute.sessionID == sessionID)
    #expect(decodedRoute.activityKind == .running)
    #expect(decodedRoute.points.count == 2)

    let dirValues = try receivedDir.resourceValues(forKeys: [.isExcludedFromBackupKey])
    let routeFileValues = try persistedRoute.url.resourceValues(forKeys: [.isExcludedFromBackupKey])
    #expect(dirValues.isExcludedFromBackup == true)
    #expect(routeFileValues.isExcludedFromBackup == true)

    let encodedMTrace = try MTraceExporter.encodeJSONL(
        sessionID: sessionID,
        exerciseID: SupportedWatchCandidateExercise.dumbbell_bicep_curl.rawValue,
        wearSide: .left,
        samples: [],
        summary: nil
    )
    let tempMTraceSource = stagingDir.appending(path: "temp-mtrace.tmp")
    try encodedMTrace.write(to: tempMTraceSource)

    let persistedMTrace = try #require(
        SystemPhoneWatchTransport.persistReceivedAuxiliaryFile(
            from: tempMTraceSource,
            metadata: [
                ConnectivityKeys.fileKindKey: ConnectivityKeys.mtraceFileKind,
                ConnectivityKeys.fileSessionIDKey: sessionID.uuidString
            ],
            into: receivedDir
        )
    )
    #expect(persistedMTrace.kind == ConnectivityKeys.mtraceFileKind)
    #expect(persistedMTrace.url.lastPathComponent.hasPrefix("mtrace-\(sessionID.uuidString)-"))
    #expect(persistedMTrace.url.lastPathComponent.hasSuffix(".mtrace.jsonl"))
    #expect(try Data(contentsOf: persistedMTrace.url) == encodedMTrace)
    let mtraceFileValues = try persistedMTrace.url.resourceValues(forKeys: [.isExcludedFromBackupKey])
    #expect(mtraceFileValues.isExcludedFromBackup == true)

    // 拒绝未知或路径穿越 kind，不生成任何落盘文件。
    let tempEvilSource = stagingDir.appending(path: "temp-evil.tmp")
    try Data("evil".utf8).write(to: tempEvilSource)
    let rejected = SystemPhoneWatchTransport.persistReceivedAuxiliaryFile(
        from: tempEvilSource,
        metadata: [ConnectivityKeys.fileKindKey: "../evil"],
        into: receivedDir
    )
    #expect(rejected == nil)
}

@Test func coldLaunchRecoversJournalEventWithOriginalIdentityAndAckClearsBothStores() async throws {
    let folder = makeTempFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let session = UUID()
    let journal = LocalJournal(folder: folder)
    let draft = try await journal.linkedDraft(exerciseID: "bodyweight-squat", sessionID: session, detectedReps: 7)
    let saved = try await journal.confirm(draft, reps: 8, expectedRevision: 0)
    let event = try #require(try await journal.pendingSyncEvents().first)
    let store = PhoneOutboxStore(folder: folder)
    try await store.save(PhoneSyncOutbox(linkedSessionID: session))
    let transport = MockPhoneWatchTransport()
    let adapter = PhoneConnectivityAdapter(outboxStore: store, transport: transport,
                                           launcher: MockWatchAppLauncher(), journal: journal)
    await adapter.activate()
    try await adapter.enqueueSetConfirmed(saved, sessionID: session, elapsedMs: 0)
    let data = try #require(transport.transferredUserInfos.first?[ConnectivityKeys.eventUserInfoKey])
    #expect(try SyncEnvelope.decode(data).eventID == event.eventID)
    #expect(transport.transferredUserInfos.count == 1)
    let ack = try makeAckData(for: event.eventID, sessionID: session)
    transport.emit(.receivedUserInfo([ConnectivityKeys.eventUserInfoKey: ack]))
    let acknowledged = await waitUntil { await adapter.currentLinkSnapshot().pendingEventCount == 0 }
    #expect(acknowledged)
    #expect(try await journal.pendingSyncEvents().isEmpty)
    #expect(try await store.load().pending.isEmpty)
    try await adapter.enqueueSetConfirmed(saved, sessionID: session, elapsedMs: 0)
    #expect(transport.transferredUserInfos.count == 1)
}
