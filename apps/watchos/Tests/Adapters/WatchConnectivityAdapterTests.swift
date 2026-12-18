import Foundation
import Testing
import TrainingCore
@testable import LymmaWatch

// MARK: - Test Doubles

final class MockWatchSessionTransport: WatchSessionTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var _isSupported = true
    private var _isActivated = true
    private var _isReachable = true
    private var _outstandingIDs = Set<UUID>()
    private var _autoCompleteTelemetry = true
    private var _hangControlMessages = false
    private var _pendingTelemetryCompletions: [@Sendable (Bool) -> Void] = []
    private var _pendingControlCompletions: [@Sendable (Result<Data, any Error>) -> Void] = []
    private var _transferredEvents: [Data] = []
    private var _publishedContexts: [Data] = []
    private var _sentTelemetry: [Data] = []
    private var _sentControls: [Data] = []
    private var _operationLog: [String] = []
    private var _eventHandler: (@Sendable (WatchTransportEvent) -> Void)?
    private var _controlResponder: (@Sendable (Data) -> Result<Data, any Error>)?

    var isSupported: Bool {
        lock.lock(); defer { lock.unlock() }
        return _isSupported
    }

    var isActivated: Bool {
        lock.lock(); defer { lock.unlock() }
        return _isActivated
    }

    var isReachable: Bool {
        lock.lock(); defer { lock.unlock() }
        return _isReachable
    }

    var transferredEvents: [Data] {
        lock.lock(); defer { lock.unlock() }
        return _transferredEvents
    }

    var publishedContexts: [Data] {
        lock.lock(); defer { lock.unlock() }
        return _publishedContexts
    }

    var sentTelemetry: [Data] {
        lock.lock(); defer { lock.unlock() }
        return _sentTelemetry
    }

    var sentControls: [Data] {
        lock.lock(); defer { lock.unlock() }
        return _sentControls
    }

    var operationLog: [String] {
        lock.lock(); defer { lock.unlock() }
        return _operationLog
    }

    func configure(
        isActivated: Bool? = nil,
        isReachable: Bool? = nil,
        autoCompleteTelemetry: Bool? = nil,
        hangControlMessages: Bool? = nil
    ) {
        lock.lock()
        if let isActivated { _isActivated = isActivated }
        if let isReachable { _isReachable = isReachable }
        if let autoCompleteTelemetry { _autoCompleteTelemetry = autoCompleteTelemetry }
        if let hangControlMessages { _hangControlMessages = hangControlMessages }
        lock.unlock()
    }

    func setOutstandingEventIDs(_ ids: Set<UUID>) {
        lock.lock()
        _outstandingIDs = ids
        lock.unlock()
    }

    func addOutstandingEventID(_ id: UUID) {
        lock.lock()
        _outstandingIDs.insert(id)
        lock.unlock()
    }

    func removeOutstandingEventID(_ id: UUID) {
        lock.lock()
        _outstandingIDs.remove(id)
        lock.unlock()
    }

    func setControlResponder(_ responder: (@Sendable (Data) -> Result<Data, any Error>)?) {
        lock.lock()
        _controlResponder = responder
        lock.unlock()
    }

    func completeNextPendingTelemetry(succeeded: Bool) {
        lock.lock()
        let completion = _pendingTelemetryCompletions.isEmpty ? nil : _pendingTelemetryCompletions.removeFirst()
        lock.unlock()
        completion?(succeeded)
    }

    func completeNextPendingControl(_ result: Result<Data, any Error>) {
        lock.lock()
        let completion = _pendingControlCompletions.isEmpty ? nil : _pendingControlCompletions.removeFirst()
        lock.unlock()
        completion?(result)
    }

    func simulate(_ event: WatchTransportEvent) {
        lock.lock()
        let handler = _eventHandler
        lock.unlock()
        handler?(event)
    }

    func setEventHandler(_ handler: @escaping @Sendable (WatchTransportEvent) -> Void) {
        lock.lock()
        _eventHandler = handler
        lock.unlock()
    }

    func activate() {}

    func outstandingEventIDs() -> Set<UUID> {
        lock.lock(); defer { lock.unlock() }
        return _outstandingIDs
    }

    func transferEventData(_ data: Data) {
        lock.lock()
        _transferredEvents.append(data)
        _operationLog.append("transferUserInfo")
        lock.unlock()
    }

    func updateContextMirrorData(_ data: Data) throws {
        lock.lock()
        _publishedContexts.append(data)
        _operationLog.append("contextMirror")
        lock.unlock()
    }

    func sendControlData(
        _ data: Data,
        completion: @escaping @Sendable (Result<Data, any Error>) -> Void
    ) {
        lock.lock()
        _sentControls.append(data)
        _operationLog.append("control")
        let hang = _hangControlMessages
        if hang {
            _pendingControlCompletions.append(completion)
        }
        let responder = _controlResponder
        lock.unlock()
        if hang {
            return
        }
        if let responder {
            completion(responder(data))
        } else {
            completion(.failure(TrainingFailure.unavailable))
        }
    }

    func sendTelemetryData(
        _ data: Data,
        completion: @escaping @Sendable (Bool) -> Void
    ) {
        lock.lock()
        _sentTelemetry.append(data)
        _operationLog.append("telemetry")
        let auto = _autoCompleteTelemetry
        if !auto {
            _pendingTelemetryCompletions.append(completion)
        }
        lock.unlock()
        if auto {
            completion(true)
        }
    }
}

private final class MutableDateBox: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    init(_ initial: Date) {
        self.current = initial
    }

    func now() -> Date {
        lock.lock(); defer { lock.unlock() }
        return current
    }

    func advance(by seconds: TimeInterval) {
        lock.lock()
        current = current.addingTimeInterval(seconds)
        lock.unlock()
    }
}

private func makeSamplePacket(sessionID: UUID, sequence: UInt32) -> WristTelemetryPacket {
    let sample = WristMotionSample(
        monotonicMs: Int64(sequence) * 200,
        qx: 0, qy: 0, qz: 0, qw: 1,
        rx: 45, ry: -10, rz: 15,
        ax: 0.1, ay: 0.2, az: 0.05,
        gx: 0, gy: 0, gz: -1
    )
    return WristTelemetryPacket(
        sessionID: sessionID,
        sequence: sequence,
        firstSampleIndex: (sequence - 1) * 10,
        flags: [.wristLeft, .calibrated],
        requestedRateHz: 50,
        actualRateDeciHz: 500,
        droppedPackets: 0,
        samples: [sample]
    )
}

private func makeLinkedWatchStack(
    baseDate: Date = Date(timeIntervalSince1970: 1_766_044_800),
    sessionID: UUID = UUID()
) async throws -> (
    folder: URL,
    store: WorkoutReceiptStore,
    transport: MockWatchSessionTransport,
    connectivity: WatchConnectivityAdapter,
    workout: HealthKitWorkoutAdapter,
    clock: MutableDateBox,
    sessionID: UUID
) {
    let folder = FileManager.default.temporaryDirectory
        .appending(path: "lymma-wc-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
    let store = WorkoutReceiptStore(folder: folder)
    let clock = MutableDateBox(baseDate)
    let transport = MockWatchSessionTransport()
    transport.setControlResponder { raw in
        guard let command = try? WatchControlCommand.decode(raw) else {
            return .failure(TrainingFailure.invalidInput)
        }
        let linkedID: UUID?
        switch command {
        case .confirmLink(let handshake), .proposeLink(let handshake):
            linkedID = handshake.sessionID
        default:
            linkedID = nil
        }
        let reply = WatchControlReply(
            ok: true,
            sessionID: linkedID,
            phaseRaw: WorkoutPhase.running.phaseRaw,
            elapsedMs: 0,
            isPaused: false,
            linkedSessionID: linkedID,
            errorCode: nil,
            repliedAtUnixMs: Int64(clock.now().timeIntervalSince1970 * 1000)
        )
        return (try? reply.encoded()).map(Result.success) ?? .failure(TrainingFailure.invalidInput)
    }
    let connectivity = WatchConnectivityAdapter(transport: transport, clock: { clock.now() })
    let driver = StubDriverForConnectivity()
    let sampler = StubSamplerForConnectivity()
    let workout = HealthKitWorkoutAdapter(
        driver: driver,
        sampler: sampler,
        receiptStore: store,
        connectivity: connectivity,
        now: { clock.now() }
    )
    await connectivity.activate()
    await connectivity.bind(handler: workout)

    let handshake = SessionHandshake(
        sessionID: sessionID,
        initiator: .phone,
        issuedAtUTC: baseDate,
        senderClockUnixMs: Int64(baseDate.timeIntervalSince1970 * 1000)
    )
    await workout.acceptLinkProposal(handshake)
    return (folder, store, transport, connectivity, workout, clock, sessionID)
}

private final class StubDriverForConnectivity: WatchWorkoutDriver, @unchecked Sendable {
    func setEventHandler(_ handler: @escaping @Sendable (WatchWorkoutDriverEvent) -> Void) {}
    func requestStrengthAuthorization() async -> WatchWorkoutAuthStatus { .authorized }
    func startStrengthSession(configuration: WorkoutLaunchConfig, startDate: Date) async throws(TrainingFailure) {}
    func pauseSession() async {}
    func resumeSession() async {}
    func finishAndSaveSession(endDate: Date) async throws(TrainingFailure) -> UUID { UUID() }
    func recoverActiveSession() async -> WatchWorkoutRecoveryResult { .none }
    func verifyWorkoutExists(uuid: UUID) async -> Bool { false }
}

private final class StubSamplerForConnectivity: WristMotionSampling, @unchecked Sendable {
    var wearSide: WearWristSide { .left }
    func start(
        sessionID: UUID,
        onPacket: @escaping @Sendable (WristTelemetryPacket) -> Void,
        onSummary: @escaping @Sendable (WristTelemetrySummary) -> Void
    ) {}
    func stop() {}
    func flushPendingBatch() -> WristTelemetryPacket? { nil }
    func recordTransportDrop() {}
    func resetSession() {}
}

// MARK: - Tests

@Test func persistBeforeAckAndNeverLeaksHealthKitUUID() async throws {
    let stack = try await makeLinkedWatchStack()
    defer { try? FileManager.default.removeItem(at: stack.folder) }

    // 模拟损坏的本地收据，确保落盘失败时绝不发送 ack。
    let corruptBytes = Data("{broken".utf8)
    try corruptBytes.write(to: stack.store.receiptFileURL)

    let setID = UUID()
    let eventID = UUID()
    let confirm = try TrainingEvent.Confirmation(
        setID: setID,
        revision: 1,
        exerciseID: "bodyweight-squat",
        exerciseVersion: 1,
        confirmedReps: 8,
        restUntilUTC: stack.clock.now().addingTimeInterval(60)
    )
    let envelope = try SyncEnvelope(
        eventID: eventID,
        sessionID: stack.sessionID,
        source: .phone,
        sequence: 1,
        elapsedMs: 10_000,
        recordedAtUTC: stack.clock.now(),
        payload: .setConfirmed(confirm)
    )
    let rawEvent = try envelope.encoded()

    stack.transport.simulate(.didReceiveUserInfoEventData(rawEvent))
    await stack.connectivity.waitUntilIdle()
    #expect(stack.transport.transferredEvents.isEmpty)
    #expect(try Data(contentsOf: stack.store.receiptFileURL) == corruptBytes)

    // 恢复健康存储并写入仅限本机的 hkWorkoutUUID 后重发同一事件：先持久化再发 ack，且 ack 不含 hkWorkoutUUID。
    try FileManager.default.removeItem(at: stack.store.receiptFileURL)
    let localHKUUID = UUID()
    var cleanReceipt = WorkoutReceipt(hkWorkoutUUID: localHKUUID)
    cleanReceipt.syncLedger.linkSession(stack.sessionID)
    try await stack.store.save(cleanReceipt)

    stack.transport.simulate(.didReceiveUserInfoEventData(rawEvent))
    await stack.connectivity.waitUntilIdle()

    #expect(stack.transport.transferredEvents.count == 1)
    let ackData = try #require(stack.transport.transferredEvents.first)
    let ackText = String(decoding: ackData, as: UTF8.self)
    #expect(!ackText.contains(localHKUUID.uuidString))

    let decodedAck = try SyncEnvelope.decode(ackData, expectedSessionID: stack.sessionID)
    #expect(decodedAck.source == .watch)
    #expect(decodedAck.payload == .ack(EventAck(ackedEventID: eventID)))

    // 验证发出 ack 时本地 receipt.json 已包含该组记录。
    let persisted = try await stack.store.load()
    #expect(persisted.syncLedger.sets[setID] == .confirmed(confirm))
    #expect(persisted.syncLedger.lastConfirmedReps == 8)
}

@Test func duplicateEventReAcksWithoutRestartingRest() async throws {
    let stack = try await makeLinkedWatchStack()
    defer { try? FileManager.default.removeItem(at: stack.folder) }

    let setID = UUID()
    let eventID = UUID()
    let restEnd = stack.clock.now().addingTimeInterval(60)
    let envelope = try SyncEnvelope(
        eventID: eventID,
        sessionID: stack.sessionID,
        source: .phone,
        sequence: 1,
        elapsedMs: 15_000,
        recordedAtUTC: stack.clock.now(),
        payload: .setConfirmed(try TrainingEvent.Confirmation(
            setID: setID,
            revision: 1,
            exerciseID: "bodyweight-squat",
            exerciseVersion: 1,
            confirmedReps: 10,
            restUntilUTC: restEnd
        ))
    )
    let raw = try envelope.encoded()

    stack.transport.simulate(.didReceiveUserInfoEventData(raw))
    await stack.connectivity.waitUntilIdle()
    #expect(stack.transport.transferredEvents.count == 1)

    let firstAck = try SyncEnvelope.decode(stack.transport.transferredEvents[0], expectedSessionID: stack.sessionID)
    stack.transport.simulate(.didFinishUserInfoTransfer(eventID: firstAck.eventID, errorDescription: nil))
    await stack.connectivity.waitUntilIdle()

    // 用户提前跳过休息，随后收到手机重发的同一条 setConfirmed。
    await stack.workout.skipRest()
    var snapIter = await stack.workout.snapshots().makeAsyncIterator()
    let afterSkip = try #require(await snapIter.next())
    #expect(afterSkip.restUntil == nil)

    stack.transport.simulate(.didReceiveUserInfoEventData(raw))
    await stack.connectivity.waitUntilIdle()

    // 应补发回执，但绝不重新启动已跳过的休息倒计时。
    #expect(stack.transport.transferredEvents.count == 2)
    let secondAck = try SyncEnvelope.decode(stack.transport.transferredEvents[1], expectedSessionID: stack.sessionID)
    #expect(secondAck.payload == .ack(EventAck(ackedEventID: eventID)))

    var snapIter2 = await stack.workout.snapshots().makeAsyncIterator()
    let afterReplay = try #require(await snapIter2.next())
    #expect(afterReplay.restUntil == nil)
    #expect(afterReplay.lastConfirmedReps == 10)
}

@Test func setDeletedBeforeSetConfirmedPreventsResurrectionAndClearsActiveRest() async throws {
    let stack = try await makeLinkedWatchStack()
    defer { try? FileManager.default.removeItem(at: stack.folder) }

    // 场景 A：乱序先到 setDeleted(rev 2)，后到旧 setConfirmed(rev 1) -> 禁止复活。
    let setA = UUID()
    let deleteA = try SyncEnvelope(
        sessionID: stack.sessionID,
        source: .phone,
        sequence: 2,
        elapsedMs: 20_000,
        recordedAtUTC: stack.clock.now(),
        payload: .setDeleted(SetDeletion(setID: setA, revision: 2))
    )
    let confirmA = try SyncEnvelope(
        sessionID: stack.sessionID,
        source: .phone,
        sequence: 1,
        elapsedMs: 10_000,
        recordedAtUTC: stack.clock.now().addingTimeInterval(-10),
        payload: .setConfirmed(try TrainingEvent.Confirmation(
            setID: setA,
            revision: 1,
            exerciseID: "bodyweight-squat",
            exerciseVersion: 1,
            confirmedReps: 8,
            restUntilUTC: stack.clock.now().addingTimeInterval(60)
        ))
    )

    stack.transport.simulate(.didReceiveUserInfoEventData(try deleteA.encoded()))
    stack.transport.simulate(.didReceiveUserInfoEventData(try confirmA.encoded()))
    await stack.connectivity.waitUntilIdle()

    #expect(stack.transport.transferredEvents.count == 2)
    let persistedA = try await stack.store.load()
    #expect(persistedA.syncLedger.sets[setA] == .deleted(revision: 2))
    #expect(persistedA.syncLedger.activeRestUntilUTC == nil)
    #expect(persistedA.syncLedger.lastConfirmedReps == nil)

    // 场景 B：当前组正处于休息中，随后收到 setDeleted(rev 2) -> 立即清零休息并更新上组次数。
    let setB = UUID()
    let confirmB = try SyncEnvelope(
        sessionID: stack.sessionID,
        source: .phone,
        sequence: 3,
        elapsedMs: 30_000,
        recordedAtUTC: stack.clock.now().addingTimeInterval(10),
        payload: .setConfirmed(try TrainingEvent.Confirmation(
            setID: setB,
            revision: 1,
            exerciseID: "dumbbell-row",
            exerciseVersion: 1,
            confirmedReps: 12,
            restUntilUTC: stack.clock.now().addingTimeInterval(90)
        ))
    )
    stack.transport.simulate(.didReceiveUserInfoEventData(try confirmB.encoded()))
    await stack.connectivity.waitUntilIdle()

    var snap1 = await stack.workout.snapshots().makeAsyncIterator()
    let withRest = try #require(await snap1.next())
    #expect(withRest.lastConfirmedReps == 12)
    #expect(withRest.restUntil != nil)

    let deleteB = try SyncEnvelope(
        sessionID: stack.sessionID,
        source: .phone,
        sequence: 4,
        elapsedMs: 35_000,
        recordedAtUTC: stack.clock.now().addingTimeInterval(15),
        payload: .setDeleted(SetDeletion(setID: setB, revision: 2))
    )
    stack.transport.simulate(.didReceiveUserInfoEventData(try deleteB.encoded()))
    await stack.connectivity.waitUntilIdle()

    var snap2 = await stack.workout.snapshots().makeAsyncIterator()
    let afterDelete = try #require(await snap2.next())
    #expect(afterDelete.restUntil == nil)
    #expect(afterDelete.lastConfirmedReps == nil)
}

@Test func wrongSessionIDRejectedAndUnknownSchemaSetsRequiresUpgradeWithNoAck() async throws {
    let stack = try await makeLinkedWatchStack()
    defer { try? FileManager.default.removeItem(at: stack.folder) }

    // 1. 先落盘一条有效组，验证后续异常消息不会覆盖本机数据。
    let validSetID = UUID()
    let validEvent = try SyncEnvelope(
        sessionID: stack.sessionID,
        source: .phone,
        sequence: 1,
        elapsedMs: 5_000,
        recordedAtUTC: stack.clock.now(),
        payload: .setConfirmed(try TrainingEvent.Confirmation(
            setID: validSetID,
            revision: 1,
            exerciseID: "bodyweight-squat",
            exerciseVersion: 1,
            confirmedReps: 6,
            restUntilUTC: nil
        ))
    )
    stack.transport.simulate(.didReceiveUserInfoEventData(try validEvent.encoded()))
    await stack.connectivity.waitUntilIdle()
    #expect(stack.transport.transferredEvents.count == 1)

    // 2. 错误 sessionID：拒绝且不发 ack。
    let wrongSessionEvent = try SyncEnvelope(
        sessionID: UUID(),
        source: .phone,
        sequence: 1,
        elapsedMs: 6_000,
        recordedAtUTC: stack.clock.now(),
        payload: .setConfirmed(try TrainingEvent.Confirmation(
            setID: UUID(),
            revision: 1,
            exerciseID: "bodyweight-squat",
            exerciseVersion: 1,
            confirmedReps: 99,
            restUntilUTC: nil
        ))
    )
    stack.transport.simulate(.didReceiveUserInfoEventData(try wrongSessionEvent.encoded()))
    await stack.connectivity.waitUntilIdle()
    #expect(stack.transport.transferredEvents.count == 1)

    // 3. 未知 schema（schema: 99）：置位 requiresUpgrade = true，保留本机数据且不发 ack。
    let unknownSchemaJSON = Data(#"""
    {
      "schema": 99,
      "eventID": "00000000-0000-4000-8000-000000000099",
      "sessionID": "\#(stack.sessionID.uuidString)",
      "source": "phone",
      "sequence": 2,
      "elapsedMs": 7000,
      "recordedAtUTC": "2026-12-18T08:00:07Z",
      "kind": "setConfirmed",
      "payload": {}
    }
    """#.utf8)
    stack.transport.simulate(.didReceiveUserInfoEventData(unknownSchemaJSON))
    await stack.connectivity.waitUntilIdle()

    #expect(stack.transport.transferredEvents.count == 1)
    var extrasIter = await stack.workout.extrasSnapshots().makeAsyncIterator()
    let extras = try #require(await extrasIter.next())
    #expect(extras.requiresUpgrade == true)

    let persisted = try await stack.store.load()
    #expect(persisted.syncLedger.lastConfirmedReps == 6)
    #expect(persisted.syncLedger.requiresUpgrade == true)
}

@Test func outstandingUserInfoTransfersCoalescesAndRetriesOnFailure() async throws {
    let stack = try await makeLinkedWatchStack()
    defer { try? FileManager.default.removeItem(at: stack.folder) }

    // 初始未激活，收到事件后先暂存回执，不调用 transferUserInfo。
    stack.transport.configure(isActivated: false, isReachable: false)

    let event = try SyncEnvelope(
        sessionID: stack.sessionID,
        source: .phone,
        sequence: 1,
        elapsedMs: 1_000,
        recordedAtUTC: stack.clock.now(),
        payload: .setConfirmed(try TrainingEvent.Confirmation(
            setID: UUID(),
            revision: 1,
            exerciseID: "bodyweight-squat",
            exerciseVersion: 1,
            confirmedReps: 8,
            restUntilUTC: nil
        ))
    )
    stack.transport.simulate(.didReceiveUserInfoEventData(try event.encoded()))
    await stack.connectivity.waitUntilIdle()
    #expect(stack.transport.transferredEvents.isEmpty)
    #expect(await stack.connectivity.pendingAckCount == 1)

    // 激活后派发 1 次；把该 ack.eventID 标记进系统 outstandingUserInfoTransfers。
    stack.transport.configure(isActivated: true, isReachable: true)
    stack.transport.simulate(.activationChanged(isActivated: true, isReachable: true))
    await stack.connectivity.waitUntilIdle()
    #expect(stack.transport.transferredEvents.count == 1)

    let sentAck = try SyncEnvelope.decode(stack.transport.transferredEvents[0], expectedSessionID: stack.sessionID)
    stack.transport.addOutstandingEventID(sentAck.eventID)

    // 反复触发可达/激活事件，因系统队列已有同 eventID，绝不重复入队。
    stack.transport.simulate(.reachabilityChanged(isReachable: true))
    stack.transport.simulate(.activationChanged(isActivated: true, isReachable: true))
    await stack.connectivity.waitUntilIdle()
    #expect(stack.transport.transferredEvents.count == 1)

    // 模拟系统传输失败并移出 outstanding，恢复可达后自动重试同一 eventID。
    stack.transport.removeOutstandingEventID(sentAck.eventID)
    stack.transport.simulate(.didFinishUserInfoTransfer(eventID: sentAck.eventID, errorDescription: "transportError"))
    await stack.connectivity.waitUntilIdle()
    #expect(await stack.connectivity.pendingAckCount == 1)

    stack.transport.simulate(.reachabilityChanged(isReachable: true))
    await stack.connectivity.waitUntilIdle()
    #expect(stack.transport.transferredEvents.count == 2)
    let retriedAck = try SyncEnvelope.decode(stack.transport.transferredEvents[1], expectedSessionID: stack.sessionID)
    #expect(retriedAck.eventID == sentAck.eventID)

    // 传输成功后清理 pending。
    stack.transport.simulate(.didFinishUserInfoTransfer(eventID: sentAck.eventID, errorDescription: nil))
    await stack.connectivity.waitUntilIdle()
    #expect(await stack.connectivity.pendingAckCount == 0)
}

@Test func telemetryBackpressureDropsWithoutQueueingIntoTransferUserInfo() async throws {
    let transport = MockWatchSessionTransport()
    transport.configure(isActivated: true, isReachable: true, autoCompleteTelemetry: false)
    let connectivity = WatchConnectivityAdapter(transport: transport)
    await connectivity.activate()

    let sessionID = UUID()
    // 连续发 4 包在途，全部放行且每包严格 576 字节。
    for seq in UInt32(1)...4 {
        let accepted = await connectivity.sendTelemetryPacket(makeSamplePacket(sessionID: sessionID, sequence: seq))
        #expect(accepted == true)
    }
    #expect(transport.sentTelemetry.count == 4)
    #expect(transport.sentTelemetry.allSatisfy { $0.count == WristTelemetryPacket.wireByteCount })

    // 第 5、6 包触发背压（inFlight == 4）：直接丢弃，绝不落入 transferUserInfo。
    let fifth = await connectivity.sendTelemetryPacket(makeSamplePacket(sessionID: sessionID, sequence: 5))
    let sixth = await connectivity.sendTelemetryPacket(makeSamplePacket(sessionID: sessionID, sequence: 6))
    #expect(fifth == false)
    #expect(sixth == false)
    #expect(await connectivity.droppedTelemetryCount == 2)
    #expect(transport.sentTelemetry.count == 4)
    #expect(transport.transferredEvents.isEmpty)

    // 释放 1 个在途槽位后，第 7 包重新允许发送。
    transport.completeNextPendingTelemetry(succeeded: true)
    // 等待 telemetry completion Task 回到 actor 递减计数。
    var acceptedSeventh = false
    for _ in 0..<20 {
        if await connectivity.sendTelemetryPacket(makeSamplePacket(sessionID: sessionID, sequence: 7)) {
            acceptedSeventh = true
            break
        }
        try await Task.sleep(for: .milliseconds(5))
    }
    #expect(acceptedSeventh == true)
    #expect(transport.transferredEvents.isEmpty)

    // 不可达时立即丢弃且绝不入可靠队列。
    transport.configure(isReachable: false)
    let offline = await connectivity.sendTelemetryPacket(makeSamplePacket(sessionID: sessionID, sequence: 8))
    #expect(offline == false)
    #expect(transport.transferredEvents.isEmpty)
}

@Test func flushTelemetryAndMirrorBeforeEndMaintainsStrictOrdering() async throws {
    let transport = MockWatchSessionTransport()
    transport.configure(isActivated: true, isReachable: true, autoCompleteTelemetry: true)
    let clock = MutableDateBox(Date(timeIntervalSince1970: 1_766_044_800))
    let connectivity = WatchConnectivityAdapter(transport: transport, clock: { clock.now() })
    await connectivity.activate()

    let sessionID = UUID()
    let finalPacket = makeSamplePacket(sessionID: sessionID, sequence: 9)
    let endMirror = WatchContextSnapshot(
        sessionID: sessionID,
        phaseRaw: WorkoutPhase.ending.phaseRaw,
        elapsedMs: 120_000,
        isPaused: false,
        updatedAtUTC: clock.now()
    )

    await connectivity.flushTelemetryAndMirrorBeforeEnd(finalPacket, endMirror: endMirror)

    #expect(transport.operationLog == ["telemetry", "contextMirror"])
    #expect(transport.sentTelemetry.count == 1)
    #expect(transport.sentTelemetry[0].count == WristTelemetryPacket.wireByteCount)
    #expect(transport.publishedContexts.count == 1)
    let decodedMirror = try WatchContextSnapshot.decode(transport.publishedContexts[0])
    #expect(decodedMirror == endMirror)
}

@Test func contextMirrorThrottlesSteadyTicksButPublishesStructuralChangesImmediately() async throws {
    let transport = MockWatchSessionTransport()
    let clock = MutableDateBox(Date(timeIntervalSince1970: 1_766_044_800))
    let connectivity = WatchConnectivityAdapter(transport: transport, clock: { clock.now() })
    await connectivity.activate()

    let sessionID = UUID()
    let base = WatchContextSnapshot(
        sessionID: sessionID,
        phaseRaw: "running",
        elapsedMs: 1_000,
        isPaused: false,
        updatedAtUTC: clock.now()
    )
    await connectivity.publishContextMirror(base)
    #expect(transport.publishedContexts.count == 1)

    // 0.3 秒后稳态刷新被 1 Hz 限频丢弃。
    clock.advance(by: 0.3)
    await connectivity.publishContextMirror(WatchContextSnapshot(
        sessionID: sessionID,
        phaseRaw: "running",
        elapsedMs: 1_300,
        isPaused: false,
        updatedAtUTC: clock.now()
    ))
    #expect(transport.publishedContexts.count == 1)

    // 0.5 秒时阶段变为 paused（结构变更），立即突破节流发布。
    clock.advance(by: 0.2)
    await connectivity.publishContextMirror(WatchContextSnapshot(
        sessionID: sessionID,
        phaseRaw: "paused",
        elapsedMs: 1_500,
        isPaused: true,
        updatedAtUTC: clock.now()
    ))
    #expect(transport.publishedContexts.count == 2)

    // 再过 1.1 秒后稳态更新放行。
    clock.advance(by: 1.1)
    await connectivity.publishContextMirror(WatchContextSnapshot(
        sessionID: sessionID,
        phaseRaw: "paused",
        elapsedMs: 1_500,
        isPaused: true,
        updatedAtUTC: clock.now()
    ))
    #expect(transport.publishedContexts.count == 3)
}

@Test func hangingTelemetryDuringEndFlushCompletesWithinTimeoutWithoutDeadlock() async throws {
    let transport = MockWatchSessionTransport()
    transport.configure(isActivated: true, isReachable: true, autoCompleteTelemetry: false)
    let clock = MutableDateBox(Date(timeIntervalSince1970: 1_766_044_800))
    let connectivity = WatchConnectivityAdapter(transport: transport, clock: { clock.now() })
    await connectivity.activate()

    let sessionID = UUID()
    let finalPacket = makeSamplePacket(sessionID: sessionID, sequence: 1)
    let endMirror = WatchContextSnapshot(
        sessionID: sessionID,
        phaseRaw: WorkoutPhase.ending.phaseRaw,
        elapsedMs: 42_000,
        isPaused: false,
        updatedAtUTC: clock.now()
    )

    let start = ContinuousClock.now
    await connectivity.flushTelemetryAndMirrorBeforeEnd(
        finalPacket,
        endMirror: endMirror,
        timeoutSeconds: 0.1
    )
    let elapsed = start.duration(to: .now)

    #expect(elapsed < .seconds(2))
    #expect(transport.operationLog == ["telemetry", "contextMirror"])
    #expect(transport.sentTelemetry.count == 1)
    #expect(transport.publishedContexts.count == 1)
    #expect(await connectivity.droppedTelemetryCount == 1)
    let decodedMirror = try WatchContextSnapshot.decode(transport.publishedContexts[0])
    #expect(decodedMirror == endMirror)

    // 超时之后底层补调迟到的回调，不能触发双次 resume 崩溃。
    transport.completeNextPendingTelemetry(succeeded: true)
}

@Test func hangingControlMessageReturnsNilOnTimeoutWithoutDeadlock() async throws {
    let transport = MockWatchSessionTransport()
    transport.configure(isActivated: true, isReachable: true, hangControlMessages: true)
    let clock = MutableDateBox(Date(timeIntervalSince1970: 1_766_044_800))
    let connectivity = WatchConnectivityAdapter(transport: transport, clock: { clock.now() })
    await connectivity.activate()

    let start = ContinuousClock.now
    let reply = await connectivity.sendControlMessage(.status, timeoutSeconds: 0.1)
    let elapsed = start.duration(to: .now)

    #expect(reply == nil)
    #expect(elapsed < .seconds(2))
    #expect(transport.sentControls.count == 1)

    // 超时之后底层补调迟到的回复，不能触发双次 resume 崩溃。
    let lateReply = WatchControlReply(
        ok: true,
        sessionID: nil,
        phaseRaw: WorkoutPhase.idle.phaseRaw,
        elapsedMs: 0,
        isPaused: false,
        linkedSessionID: nil,
        errorCode: nil,
        repliedAtUnixMs: Int64(clock.now().timeIntervalSince1970 * 1000)
    )
    transport.completeNextPendingControl(.success(try lateReply.encoded()))
}

@Test func sameEventIDWithDifferentContentIsRejectedEndToEndWithZeroAck() async throws {
    let stack = try await makeLinkedWatchStack()
    defer { try? FileManager.default.removeItem(at: stack.folder) }

    let sharedEventID = UUID()
    let setID = UUID()
    let original = try SyncEnvelope(
        eventID: sharedEventID,
        sessionID: stack.sessionID,
        source: .phone,
        sequence: 1,
        elapsedMs: 10_000,
        recordedAtUTC: stack.clock.now(),
        payload: .setConfirmed(try TrainingEvent.Confirmation(
            setID: setID,
            revision: 1,
            exerciseID: "bodyweight-squat",
            exerciseVersion: 1,
            confirmedReps: 8,
            restUntilUTC: nil
        ))
    )
    stack.transport.simulate(.didReceiveUserInfoEventData(try original.encoded()))
    await stack.connectivity.waitUntilIdle()
    #expect(stack.transport.transferredEvents.count == 1)

    let firstAck = try SyncEnvelope.decode(stack.transport.transferredEvents[0], expectedSessionID: stack.sessionID)
    stack.transport.simulate(.didFinishUserInfoTransfer(eventID: firstAck.eventID, errorDescription: nil))
    await stack.connectivity.waitUntilIdle()
    #expect(await stack.connectivity.pendingAckCount == 0)

    // 同 eventID 不同内容：端到端拒绝、不发任何 ack，且保留原始已落盘记录。
    let tampered = try SyncEnvelope(
        eventID: sharedEventID,
        sessionID: stack.sessionID,
        source: .phone,
        sequence: 1,
        elapsedMs: 10_000,
        recordedAtUTC: stack.clock.now(),
        payload: .setConfirmed(try TrainingEvent.Confirmation(
            setID: setID,
            revision: 1,
            exerciseID: "bodyweight-squat",
            exerciseVersion: 1,
            confirmedReps: 15,
            restUntilUTC: nil
        ))
    )
    stack.transport.simulate(.didReceiveUserInfoEventData(try tampered.encoded()))
    await stack.connectivity.waitUntilIdle()

    #expect(stack.transport.transferredEvents.count == 1)
    #expect(await stack.connectivity.pendingAckCount == 0)
    let persisted = try await stack.store.load()
    #expect(persisted.syncLedger.lastConfirmedReps == 8)
}

@Test func ackRetryTimerPreservesEarliestRetryAcrossMultipleFailures() async throws {
    let stack = try await makeLinkedWatchStack()
    defer { try? FileManager.default.removeItem(at: stack.folder) }

    let t0 = stack.clock.now()
    let event1 = try SyncEnvelope(
        sessionID: stack.sessionID,
        source: .phone,
        sequence: 1,
        elapsedMs: 5_000,
        recordedAtUTC: t0,
        payload: .setConfirmed(try TrainingEvent.Confirmation(
            setID: UUID(),
            revision: 1,
            exerciseID: "bodyweight-squat",
            exerciseVersion: 1,
            confirmedReps: 8,
            restUntilUTC: nil
        ))
    )
    let event2 = try SyncEnvelope(
        sessionID: stack.sessionID,
        source: .phone,
        sequence: 2,
        elapsedMs: 6_000,
        recordedAtUTC: t0.addingTimeInterval(1),
        payload: .setConfirmed(try TrainingEvent.Confirmation(
            setID: UUID(),
            revision: 1,
            exerciseID: "bodyweight-squat",
            exerciseVersion: 1,
            confirmedReps: 10,
            restUntilUTC: nil
        ))
    )

    stack.transport.simulate(.didReceiveUserInfoEventData(try event1.encoded()))
    stack.transport.simulate(.didReceiveUserInfoEventData(try event2.encoded()))
    await stack.connectivity.waitUntilIdle()
    #expect(stack.transport.transferredEvents.count == 2)

    let ack1 = try SyncEnvelope.decode(stack.transport.transferredEvents[0], expectedSessionID: stack.sessionID)
    let ack2 = try SyncEnvelope.decode(stack.transport.transferredEvents[1], expectedSessionID: stack.sessionID)

    // ack1 在 t0 失败 -> 下次重试 t0 + 2.0s。
    stack.transport.simulate(.didFinishUserInfoTransfer(eventID: ack1.eventID, errorDescription: "err1"))
    await stack.connectivity.waitUntilIdle()
    #expect(await stack.connectivity.nextScheduledAckRetryAt == t0.addingTimeInterval(2.0))

    // 0.5 秒后 ack2 失败 -> 下次重试 t0 + 2.5s（更晚），绝不能覆盖或取消更早的 t0 + 2.0s 定时器。
    stack.clock.advance(by: 0.5)
    stack.transport.simulate(.didFinishUserInfoTransfer(eventID: ack2.eventID, errorDescription: "err2"))
    await stack.connectivity.waitUntilIdle()
    #expect(await stack.connectivity.nextScheduledAckRetryAt == t0.addingTimeInterval(2.0))

    // 将时钟推进至 t0 + 2.0s：ack1 定时器触发并重发 ack1，同时 pumpPendingAcks 自动为 ack2 排程 t0 + 2.5s。
    stack.clock.advance(by: 1.5)
    var ack1Retried = false
    for _ in 0..<150 {
        if stack.transport.transferredEvents.count >= 3 {
            ack1Retried = true
            break
        }
        try await Task.sleep(for: .milliseconds(20))
    }
    #expect(ack1Retried)
    let thirdTransfer = try SyncEnvelope.decode(stack.transport.transferredEvents[2], expectedSessionID: stack.sessionID)
    #expect(thirdTransfer.eventID == ack1.eventID)
    #expect(await stack.connectivity.nextScheduledAckRetryAt == t0.addingTimeInterval(2.5))

    // 再推进 0.5 秒至 t0 + 2.5s：ack2 定时器触发并重发 ack2。
    stack.clock.advance(by: 0.5)
    var ack2Retried = false
    for _ in 0..<100 {
        if stack.transport.transferredEvents.count >= 4 {
            ack2Retried = true
            break
        }
        try await Task.sleep(for: .milliseconds(20))
    }
    #expect(ack2Retried)
    let fourthTransfer = try SyncEnvelope.decode(stack.transport.transferredEvents[3], expectedSessionID: stack.sessionID)
    #expect(fourthTransfer.eventID == ack2.eventID)
    #expect(await stack.connectivity.nextScheduledAckRetryAt == nil)

    // 反向场景：更晚的重试先入队（ack1 第 2 次失败 -> +4.0s），更早的重试后到达（ack3 第 1 次失败 -> +2.2s）应前移定时器。
    let t1 = stack.clock.now()
    stack.transport.simulate(.didFinishUserInfoTransfer(eventID: ack1.eventID, errorDescription: "err1-second"))
    await stack.connectivity.waitUntilIdle()
    #expect(await stack.connectivity.nextScheduledAckRetryAt == t1.addingTimeInterval(4.0))

    let event3 = try SyncEnvelope(
        sessionID: stack.sessionID,
        source: .phone,
        sequence: 3,
        elapsedMs: 9_000,
        recordedAtUTC: t1,
        payload: .setConfirmed(try TrainingEvent.Confirmation(
            setID: UUID(),
            revision: 1,
            exerciseID: "bodyweight-squat",
            exerciseVersion: 1,
            confirmedReps: 12,
            restUntilUTC: nil
        ))
    )
    stack.transport.simulate(.didReceiveUserInfoEventData(try event3.encoded()))
    await stack.connectivity.waitUntilIdle()
    let ack3 = try SyncEnvelope.decode(stack.transport.transferredEvents[4], expectedSessionID: stack.sessionID)

    stack.clock.advance(by: 0.2)
    stack.transport.simulate(.didFinishUserInfoTransfer(eventID: ack3.eventID, errorDescription: "err3"))
    await stack.connectivity.waitUntilIdle()
    #expect(await stack.connectivity.nextScheduledAckRetryAt == t1.addingTimeInterval(2.2))

    // 清理挂起定时器。
    stack.transport.simulate(.didFinishUserInfoTransfer(eventID: ack1.eventID, errorDescription: nil))
    stack.transport.simulate(.didFinishUserInfoTransfer(eventID: ack2.eventID, errorDescription: nil))
    stack.transport.simulate(.didFinishUserInfoTransfer(eventID: ack3.eventID, errorDescription: nil))
    await stack.connectivity.waitUntilIdle()
    #expect(await stack.connectivity.pendingAckCount == 0)
    #expect(await stack.connectivity.nextScheduledAckRetryAt == nil)
}
