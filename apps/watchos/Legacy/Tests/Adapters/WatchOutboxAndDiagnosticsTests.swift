import Foundation
import Testing
import TrainingCore
@testable import LymmaWatch

// MARK: - Isolated Test Doubles

private struct OutboxTransferredFileRecord: Sendable {
    let url: URL
    let metadata: [String: String]
}

private final class OutboxMockTransport: WatchSessionTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var _isSupported = true
    private var _isActivated = true
    private var _isReachable = true
    private var _outstandingEventIDs = Set<UUID>()
    private var _outstandingSegmentIDs = Set<UUID>()
    private var _outstandingFileURLs = Set<URL>()
    private var _transferredEvents: [Data] = []
    private var _transferredSegments: [Data] = []
    private var _transferredFiles: [OutboxTransferredFileRecord] = []
    private var _publishedContexts: [Data] = []
    private var _sentTelemetry: [Data] = []
    private var _eventHandler: (@Sendable (WatchTransportEvent) -> Void)?
    private var _controlResponder: (@Sendable (Data) -> Result<Data, any Error>)?

    var isSupported: Bool { lock.withLock { _isSupported } }
    var isActivated: Bool { lock.withLock { _isActivated } }
    var isReachable: Bool { lock.withLock { _isReachable } }

    var transferredEvents: [Data] { lock.withLock { _transferredEvents } }
    var transferredSegments: [Data] { lock.withLock { _transferredSegments } }
    var transferredFiles: [OutboxTransferredFileRecord] { lock.withLock { _transferredFiles } }
    var publishedContexts: [Data] { lock.withLock { _publishedContexts } }
    var sentTelemetry: [Data] { lock.withLock { _sentTelemetry } }

    func configure(
        isSupported: Bool? = nil,
        isActivated: Bool? = nil,
        isReachable: Bool? = nil
    ) {
        lock.withLock {
            if let isSupported { _isSupported = isSupported }
            if let isActivated { _isActivated = isActivated }
            if let isReachable { _isReachable = isReachable }
        }
    }

    func setOutstandingSegmentEventIDs(_ ids: Set<UUID>) {
        lock.withLock { _outstandingSegmentIDs = ids }
    }

    func setOutstandingFileTransferURLs(_ urls: Set<URL>) {
        lock.withLock { _outstandingFileURLs = urls }
    }

    func setControlResponder(_ responder: (@Sendable (Data) -> Result<Data, any Error>)?) {
        lock.withLock { _controlResponder = responder }
    }

    func simulate(_ event: WatchTransportEvent) {
        let handler = lock.withLock { _eventHandler }
        handler?(event)
    }

    func setEventHandler(_ handler: @escaping @Sendable (WatchTransportEvent) -> Void) {
        lock.withLock { _eventHandler = handler }
    }

    func activate() {}

    func outstandingEventIDs() -> Set<UUID> {
        lock.withLock { _outstandingEventIDs }
    }

    func outstandingSegmentEventIDs() -> Set<UUID> {
        lock.withLock { _outstandingSegmentIDs }
    }

    func outstandingFileTransferURLs() -> Set<URL> {
        lock.withLock { _outstandingFileURLs }
    }

    func transferEventData(_ data: Data) {
        lock.withLock { _transferredEvents.append(data) }
    }

    func transferSegmentData(_ data: Data) {
        lock.withLock { _transferredSegments.append(data) }
    }

    func transferFile(_ fileURL: URL, metadata: [String: String]) {
        lock.withLock {
            _transferredFiles.append(OutboxTransferredFileRecord(url: fileURL, metadata: metadata))
        }
    }

    func updateContextMirrorData(_ data: Data) throws {
        lock.withLock { _publishedContexts.append(data) }
    }

    func sendControlData(
        _ data: Data,
        completion: @escaping @Sendable (Result<Data, any Error>) -> Void
    ) {
        let responder = lock.withLock { _controlResponder }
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
        let canSend = lock.withLock { () -> Bool in
            guard _isActivated, _isReachable else { return false }
            _sentTelemetry.append(data)
            return true
        }
        completion(canSend)
    }
}

private final class OutboxTestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    init(_ initial: Date = Date(timeIntervalSince1970: 1_766_044_800)) {
        self.current = initial
    }

    func now() -> Date {
        lock.withLock { current }
    }

    func advance(by seconds: TimeInterval) {
        lock.withLock {
            current = current.addingTimeInterval(seconds)
        }
    }
}

private final class DiagnosticsMockDriver: WatchWorkoutDriver, @unchecked Sendable {
    private let lock = NSLock()
    private var _finishError: TrainingFailure?
    private var _savedWorkoutUUID = UUID()

    func configure(finishError: TrainingFailure? = nil, savedWorkoutUUID: UUID? = nil) {
        lock.withLock {
            _finishError = finishError
            if let savedWorkoutUUID {
                _savedWorkoutUUID = savedWorkoutUUID
            }
        }
    }

    private var _requestAuthCallCount = 0

    var requestStrengthAuthorizationCallCount: Int {
        lock.withLock { _requestAuthCallCount }
    }

    func setEventHandler(_ handler: @escaping @Sendable (WatchWorkoutDriverEvent) -> Void) {}
    func requestStrengthAuthorization() async -> WatchWorkoutAuthStatus {
        lock.withLock { _requestAuthCallCount += 1 }
        return .authorized
    }
    func startStrengthSession(configuration: WorkoutLaunchConfig, startDate: Date) async throws(TrainingFailure) {}
    func pauseSession() async {}
    func resumeSession() async {}

    func finishAndSaveSession(endDate: Date) async throws(TrainingFailure) -> UUID {
        let (error, uuid) = lock.withLock { (_finishError, _savedWorkoutUUID) }
        if let error {
            throw error
        }
        return uuid
    }

    func recoverActiveSession() async -> WatchWorkoutRecoveryResult { .none }
    func verifyWorkoutExists(uuid: UUID) async -> Bool { false }
}

private final class DiagnosticsMockSampler: WristMotionSampling, @unchecked Sendable {
    private let lock = NSLock()
    private var _wearSide: WearWristSide = .right
    private var _onPacket: (@Sendable (WristTelemetryPacket) -> Void)?
    private var _onSummary: (@Sendable (WristTelemetrySummary) -> Void)?

    var wearSide: WearWristSide {
        lock.withLock { _wearSide }
    }

    func setWearSide(_ side: WearWristSide) {
        lock.withLock { _wearSide = side }
    }

    func start(
        sessionID: UUID,
        onPacket: @escaping @Sendable (WristTelemetryPacket) -> Void,
        onSummary: @escaping @Sendable (WristTelemetrySummary) -> Void
    ) {
        lock.withLock {
            _onPacket = onPacket
            _onSummary = onSummary
        }
    }

    func stop() {}
    func flushPendingBatch() -> WristTelemetryPacket? { nil }
    func recordTransportDrop() {}
    func resetSession() {}

    func emitSummary(_ summary: WristTelemetrySummary) {
        let callback = lock.withLock { _onSummary }
        callback?(summary)
    }

    func emitPacket(_ packet: WristTelemetryPacket) {
        let callback = lock.withLock { _onPacket }
        callback?(packet)
    }
}

// MARK: - Helpers

private func makeSampleRouteData(sessionID: UUID) throws -> Data {
    let points = [
        RouteTrackPoint(
            elapsedSeconds: 0,
            latitude: 37.7749,
            longitude: -122.4194,
            altitudeMeters: 12.0,
            horizontalAccuracyMeters: 5.0,
            speedMetersPerSecond: 3.1
        ),
        RouteTrackPoint(
            elapsedSeconds: 10,
            latitude: 37.7752,
            longitude: -122.4194,
            altitudeMeters: 12.5,
            horizontalAccuracyMeters: 5.0,
            speedMetersPerSecond: 3.3
        ),
    ]
    return try RouteTrackCodec.encode(
        sessionID: sessionID,
        activityKind: .running,
        points: points
    )
}

private func makeSampleSegmentSummary(
    sessionID: UUID,
    eventID: UUID = UUID(),
    recordedAtUTC: Date
) -> MotionSegmentSummary {
    MotionSegmentSummary(
        eventID: eventID,
        sessionID: sessionID,
        exerciseID: SupportedWatchCandidateExercise.dumbbell_bicep_curl.rawValue,
        wearSide: .left,
        startedElapsedMs: 1_000,
        endedElapsedMs: 14_000,
        validSampleRatio: 0.98,
        candidateReps: 8,
        peakAngularVelocityDegPerSec: 165.0,
        meanTempoSeconds: 1.6,
        hasGaps: false,
        recordedAtUTC: recordedAtUTC
    )
}

private func makeSampleTelemetryPacket(sessionID: UUID, sequence: UInt32) -> WristTelemetryPacket {
    let sample = WristMotionSample(
        monotonicMs: Int64(sequence) * 200,
        qx: 0, qy: 0, qz: 0, qw: 1,
        rx: 95, ry: 0, rz: 0,
        ax: 0.15, ay: 0.05, az: 0.02,
        gx: 0, gy: -1.0, gz: 0
    )
    return WristTelemetryPacket(
        sessionID: sessionID,
        sequence: sequence,
        firstSampleIndex: (sequence - 1) * 10,
        flags: [.wristRight, .calibrated],
        requestedRateHz: 50,
        actualRateDeciHz: 498,
        droppedPackets: 0,
        samples: [sample]
    )
}

// MARK: - Tests

@Test func watchOutboxPersistsFilesAndSegmentsAcrossRestartAndDeletesOnFinish() async throws {
    let outboxFolder = FileManager.default.temporaryDirectory
        .appending(path: "lymma-outbox-restart-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: outboxFolder) }

    let clock = OutboxTestClock()
    let sessionID = UUID()
    let routeData = try makeSampleRouteData(sessionID: sessionID)
    let segment = makeSampleSegmentSummary(sessionID: sessionID, recordedAtUTC: clock.now())

    // 1. 离线且未激活状态下暂存 .lwr1 文件与 lymmSegment 摘要：写入受保护 outbox 目录，不立即派发。
    let outbox1 = WatchOutboxStore(folder: outboxFolder)
    let transport1 = OutboxMockTransport()
    transport1.configure(isSupported: true, isActivated: false, isReachable: false)
    let adapter1 = WatchConnectivityAdapter(
        transport: transport1,
        outboxStore: outbox1,
        clock: { clock.now() }
    )
    await adapter1.activate()

    let stagedURL = try #require(
        await adapter1.stageAndTransferAuxiliaryFile(
            data: routeData,
            fileExtension: "lwr1",
            kind: ConnectivityKeys.routeFileKind,
            sessionID: sessionID
        )
    )
    await adapter1.sendSegmentSummary(segment)

    #expect(transport1.transferredFiles.isEmpty)
    #expect(transport1.transferredSegments.isEmpty)
    #expect(transport1.transferredEvents.isEmpty)
    #expect(FileManager.default.fileExists(atPath: stagedURL.path))
    #expect(FileManager.default.fileExists(atPath: outbox1.manifestFileURL.path))

    // 校验目录、数据文件与清单均已排除 iCloud 备份。
    #expect(try outboxFolder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    #expect(try stagedURL.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    #expect(try outbox1.manifestFileURL.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)

    let offlineDiag = await adapter1.connectivityDiagnostics()
    #expect(offlineDiag.activated == false)
    #expect(offlineDiag.reachable == false)
    #expect(offlineDiag.pendingFiles == 1)
    #expect(offlineDiag.pendingSegments == 1)

    // 2. 模拟进程重启：新建共享同一 outboxFolder 的 WatchOutboxStore 与 WatchConnectivityAdapter，激活后自动补发。
    let outbox2 = WatchOutboxStore(folder: outboxFolder)
    let transport2 = OutboxMockTransport()
    transport2.configure(isSupported: true, isActivated: true, isReachable: true)
    let adapter2 = WatchConnectivityAdapter(
        transport: transport2,
        outboxStore: outbox2,
        clock: { clock.now() }
    )
    await adapter2.activate()

    #expect(transport2.transferredFiles.count == 1)
    #expect(transport2.transferredSegments.count == 1)
    #expect(transport2.transferredEvents.isEmpty)

    let transferredFile = try #require(transport2.transferredFiles.first)
    #expect(transferredFile.url == stagedURL)
    #expect(transferredFile.metadata[ConnectivityKeys.fileKindKey] == ConnectivityKeys.routeFileKind)
    #expect(transferredFile.metadata[ConnectivityKeys.fileSessionIDKey] == sessionID.uuidString)
    let decodedRoute = try RouteTrackCodec.decode(try Data(contentsOf: transferredFile.url))
    #expect(decodedRoute.sessionID == sessionID)
    #expect(decodedRoute.points.count == 2)

    let decodedSegment = try MotionSegmentSummary.decode(try #require(transport2.transferredSegments.first))
    #expect(decodedSegment == segment)

    // 3. 模拟传输成功回调：同时删除磁盘数据文件与清单条目，待发计数归零。
    transport2.simulate(.didFinishFileTransfer(fileURL: stagedURL, errorDescription: nil))
    transport2.simulate(.didFinishSegmentTransfer(eventID: segment.eventID, errorDescription: nil))
    await adapter2.waitUntilIdle()

    #expect(!FileManager.default.fileExists(atPath: stagedURL.path))
    let postFinishDiag = await adapter2.connectivityDiagnostics()
    #expect(postFinishDiag.pendingFiles == 0)
    #expect(postFinishDiag.pendingSegments == 0)

    let reloadedOutbox = WatchOutboxStore(folder: outboxFolder)
    #expect(await reloadedOutbox.pendingFiles().isEmpty)
    #expect(await reloadedOutbox.pendingSegments().isEmpty)
}

@Test func watchOutboxRetainsFailedFileAndRetriesOnReachabilityWithCoalescing() async throws {
    let outboxFolder = FileManager.default.temporaryDirectory
        .appending(path: "lymma-outbox-retry-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: outboxFolder) }

    let t0 = Date(timeIntervalSince1970: 1_766_044_800)
    let clock = OutboxTestClock(t0)
    let outbox = WatchOutboxStore(folder: outboxFolder)
    let transport = OutboxMockTransport()
    transport.configure(isSupported: true, isActivated: true, isReachable: true)
    let adapter = WatchConnectivityAdapter(
        transport: transport,
        outboxStore: outbox,
        clock: { clock.now() }
    )
    await adapter.activate()

    let sessionID = UUID()
    let routeData = try makeSampleRouteData(sessionID: sessionID)
    let segment = makeSampleSegmentSummary(sessionID: sessionID, recordedAtUTC: t0)

    let stagedURL = try #require(
        await adapter.stageAndTransferAuxiliaryFile(
            data: routeData,
            fileExtension: "lwr1",
            kind: ConnectivityKeys.routeFileKind,
            sessionID: sessionID
        )
    )
    await adapter.sendSegmentSummary(segment)

    #expect(transport.transferredFiles.count == 1)
    #expect(transport.transferredSegments.count == 1)

    // 1. 模拟传输失败（"offline"）：文件保留在磁盘，进入 2 秒指数退避，不丢失摘要。
    transport.simulate(.didFinishFileTransfer(fileURL: stagedURL, errorDescription: "offline"))
    transport.simulate(.didFinishSegmentTransfer(eventID: segment.eventID, errorDescription: "offline"))
    await adapter.waitUntilIdle()

    #expect(FileManager.default.fileExists(atPath: stagedURL.path))
    let failedFiles = await outbox.pendingFiles()
    #expect(failedFiles.count == 1)
    #expect(failedFiles[0].0.attemptCount == 1)
    #expect(failedFiles[0].0.nextRetryAtUTC == t0.addingTimeInterval(2.0))

    let failedSegments = await outbox.pendingSegments()
    #expect(failedSegments.count == 1)
    #expect(failedSegments[0].attemptCount == 1)
    #expect(failedSegments[0].nextRetryAtUTC == t0.addingTimeInterval(2.0))

    // 2. 退避窗口尚未到期（t0 + 1.0s）：可达变化尊重 nextRetryAtUTC，不提前重发。
    clock.advance(by: 1.0)
    transport.simulate(.reachabilityChanged(isReachable: true))
    await adapter.waitUntilIdle()
    #expect(transport.transferredFiles.count == 1)
    #expect(transport.transferredSegments.count == 1)

    // 3. 推进时钟越过退避窗口（t0 + 3.0s），但系统 outstanding 已包含该文件与摘要 -> 合并去重，绝不重复派发。
    clock.advance(by: 2.0)
    transport.setOutstandingFileTransferURLs([stagedURL.standardizedFileURL])
    transport.setOutstandingSegmentEventIDs([segment.eventID])
    transport.simulate(.reachabilityChanged(isReachable: true))
    await adapter.waitUntilIdle()
    #expect(transport.transferredFiles.count == 1)
    #expect(transport.transferredSegments.count == 1)

    // 4. 系统队列清空后再次触发可达变化 -> 立即重发。
    transport.setOutstandingFileTransferURLs([])
    transport.setOutstandingSegmentEventIDs([])
    transport.simulate(.reachabilityChanged(isReachable: true))
    await adapter.waitUntilIdle()
    #expect(transport.transferredFiles.count == 2)
    #expect(transport.transferredSegments.count == 2)

    // 5. 第二次失败 -> 退避升级至 4 秒（attemptCount == 2），文件仍保留。
    let t1 = clock.now()
    transport.simulate(.didFinishFileTransfer(fileURL: stagedURL, errorDescription: "offline-2"))
    await adapter.waitUntilIdle()
    let secondFailFiles = await outbox.pendingFiles()
    #expect(secondFailFiles.count == 1)
    #expect(secondFailFiles[0].0.attemptCount == 2)
    #expect(secondFailFiles[0].0.nextRetryAtUTC == t1.addingTimeInterval(4.0))
    #expect(FileManager.default.fileExists(atPath: stagedURL.path))

    // 6. 最终成功 -> 清理文件与清单。
    transport.simulate(.didFinishFileTransfer(fileURL: stagedURL, errorDescription: nil))
    transport.simulate(.didFinishSegmentTransfer(eventID: segment.eventID, errorDescription: nil))
    await adapter.waitUntilIdle()
    #expect(!FileManager.default.fileExists(atPath: stagedURL.path))
    let diag = await adapter.connectivityDiagnostics()
    #expect(diag.pendingFiles == 0)
    #expect(diag.pendingSegments == 0)
}

@Test func healthKitAdapterDiagnosticsSnapshotReflectsLiveStateAndZeroHaptics() async throws {
    let rootFolder = FileManager.default.temporaryDirectory
        .appending(path: "lymma-diag-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: rootFolder) }

    let receiptFolder = rootFolder.appending(path: "receipt", directoryHint: .isDirectory)
    let outboxFolder = rootFolder.appending(path: "outbox", directoryHint: .isDirectory)

    let clock = OutboxTestClock()
    let receiptStore = WorkoutReceiptStore(folder: receiptFolder)
    let outboxStore = WatchOutboxStore(folder: outboxFolder)
    let driver = DiagnosticsMockDriver()
    let sampler = DiagnosticsMockSampler()
    sampler.setWearSide(.right)
    let transport = OutboxMockTransport()
    transport.configure(isSupported: true, isActivated: true, isReachable: true)
    transport.setControlResponder { raw in
        guard let command = try? WatchControlCommand.decode(raw) else {
            return .failure(TrainingFailure.invalidInput)
        }
        let targetID: UUID?
        switch command {
        case .confirmLink(let handshake), .proposeLink(let handshake):
            targetID = handshake.sessionID
        default:
            targetID = nil
        }
        let reply = WatchControlReply(
            ok: true,
            sessionID: targetID,
            phaseRaw: WorkoutPhase.running.phaseRaw,
            elapsedMs: 0,
            isPaused: false,
            linkedSessionID: targetID,
            errorCode: nil,
            repliedAtUnixMs: Int64(clock.now().timeIntervalSince1970 * 1000)
        )
        return (try? reply.encoded()).map(Result.success) ?? .failure(TrainingFailure.invalidInput)
    }

    let connectivity = WatchConnectivityAdapter(
        transport: transport,
        outboxStore: outboxStore,
        clock: { clock.now() }
    )
    let adapter = HealthKitWorkoutAdapter(
        driver: driver,
        sampler: sampler,
        receiptStore: receiptStore,
        connectivity: connectivity,
        now: { clock.now() }
    )
    await connectivity.activate()

    // 1. 初始空闲态诊断快照：无活跃收据、50 Hz 请求频率、零触感开启。
    let idleDiag = await adapter.diagnosticsSnapshot()
    #expect(idleDiag.wcSupported == true)
    #expect(idleDiag.wcActivated == true)
    #expect(idleDiag.wcReachable == true)
    #expect(idleDiag.linkedSessionID == nil)
    #expect(idleDiag.pendingAckCount == 0)
    #expect(idleDiag.pendingSegmentCount == 0)
    #expect(idleDiag.pendingFileCount == 0)
    #expect(idleDiag.droppedTelemetryPackets == 0)
    #expect(idleDiag.requestedTelemetryHz == 50)
    #expect(idleDiag.actualTelemetryHz == nil)
    #expect(idleDiag.wearSide == .right)
    #expect(idleDiag.receiptStatus == "无活跃收据")
    #expect(idleDiag.hapticsDisabledDuringHR == true)
    // 只读诊断绝不触发 HealthKit 授权请求。
    #expect(driver.requestStrengthAuthorizationCallCount == 0)

    // 2. 启动力量训练、建立显式关联、上报 50 Hz 遥测摘要与一次离线丢包。
    await adapter.startWorkout(
        kind: .strength,
        exerciseID: SupportedWatchCandidateExercise.dumbbell_bicep_curl.rawValue
    )

    let phoneSessionID = UUID()
    let handshake = SessionHandshake(
        sessionID: phoneSessionID,
        initiator: .phone,
        issuedAtUTC: clock.now(),
        senderClockUnixMs: Int64(clock.now().timeIntervalSince1970 * 1000)
    )
    await adapter.acceptLinkProposal(handshake)

    sampler.emitSummary(
        WristTelemetrySummary(
            requestedRateHz: 50,
            actualRateHz: 49.8,
            sampleCount: 100,
            maxGapMs: 22,
            droppedPackets: 0,
            currentAngularVelocityDegPerSec: 64.0,
            peakAngularVelocityDegPerSec: 120.0,
            hasGap: false
        )
    )

    // 切至离线未激活：验证遥测丢包计数、待发 ack、待发 segment、待发 mtrace 文件全部精确反映在诊断快照中。
    transport.configure(isActivated: false, isReachable: false)
    sampler.emitPacket(makeSampleTelemetryPacket(sessionID: phoneSessionID, sequence: 1))
    await adapter.drainSensorQueue()

    let confirmEvent = try SyncEnvelope(
        sessionID: phoneSessionID,
        source: .phone,
        sequence: 1,
        elapsedMs: 12_000,
        recordedAtUTC: clock.now(),
        payload: .setConfirmed(
            try TrainingEvent.Confirmation(
                setID: UUID(),
                revision: 1,
                exerciseID: SupportedWatchCandidateExercise.dumbbell_bicep_curl.rawValue,
                exerciseVersion: 1,
                confirmedReps: 10,
                restUntilUTC: nil
            )
        )
    )
    transport.simulate(.didReceiveUserInfoEventData(try confirmEvent.encoded()))
    await connectivity.waitUntilIdle()

    let pendingSegment = makeSampleSegmentSummary(sessionID: phoneSessionID, recordedAtUTC: clock.now())
    await connectivity.sendSegmentSummary(pendingSegment)
    let exportedMTraceURL = try #require(await adapter.exportMTraceFile())
    #expect(FileManager.default.fileExists(atPath: exportedMTraceURL.path))

    let liveDiag = await adapter.diagnosticsSnapshot()
    #expect(liveDiag.wcSupported == true)
    #expect(liveDiag.wcActivated == false)
    #expect(liveDiag.wcReachable == false)
    #expect(liveDiag.linkedSessionID == phoneSessionID)
    #expect(liveDiag.pendingAckCount == 1)
    #expect(liveDiag.pendingSegmentCount == 1)
    #expect(liveDiag.pendingFileCount == 1)
    #expect(liveDiag.droppedTelemetryPackets == 1)
    #expect(liveDiag.requestedTelemetryHz == 50)
    #expect(liveDiag.actualTelemetryHz == 49.8)
    #expect(liveDiag.wearSide == .right)
    #expect(liveDiag.receiptStatus == "进行中会话")
    #expect(liveDiag.hapticsDisabledDuringHR == true)

    // 3. 保存失败 -> 诊断快照反馈 "存在未收尾收据"。
    driver.configure(finishError: .saveFailed)
    await adapter.finishAndSave()
    let failedSaveDiag = await adapter.diagnosticsSnapshot()
    #expect(failedSaveDiag.receiptStatus == "存在未收尾收据")
    #expect(failedSaveDiag.hapticsDisabledDuringHR == true)

    // 4. 清除并重开一次成功保存的会话 -> 诊断快照反馈 "已保存至 Apple 健康"。
    await adapter.dismissTerminalState()
    driver.configure(finishError: nil)
    await adapter.startStrength()
    await adapter.finishAndSave()
    let savedDiag = await adapter.diagnosticsSnapshot()
    #expect(savedDiag.receiptStatus == "已保存至 Apple 健康")
    #expect(savedDiag.hapticsDisabledDuringHR == true)

    // 5. 模拟损坏的 receipt.json -> 诊断快照反馈 "损坏（已保留原件）" 且不覆写损坏字节。
    let corruptBytes = Data("{damaged-receipt".utf8)
    try corruptBytes.write(to: receiptStore.receiptFileURL)
    let damagedDiag = await adapter.diagnosticsSnapshot()
    #expect(damagedDiag.receiptStatus == "损坏（已保留原件）")
    #expect(damagedDiag.hapticsDisabledDuringHR == true)
    #expect(try Data(contentsOf: receiptStore.receiptFileURL) == corruptBytes)
}

@Test func watchOutboxRecoversFromCorruptManifestAndBoundsSegmentsToFifty() async throws {
    let outboxFolder = FileManager.default.temporaryDirectory
        .appending(path: "lymma-outbox-corrupt-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: outboxFolder) }

    let store = WatchOutboxStore(folder: outboxFolder)
    try FileManager.default.createDirectory(at: outboxFolder, withIntermediateDirectories: true)
    let corruptBytes = Data("{corrupt-outbox-manifest".utf8)
    try corruptBytes.write(to: store.manifestFileURL)

    // 读取损坏清单不崩溃、返回空，并将原损坏文件备份隔离。
    #expect(await store.pendingFiles().isEmpty)
    #expect(await store.pendingSegments().isEmpty)

    let dirEntries = try FileManager.default.contentsOfDirectory(
        at: outboxFolder,
        includingPropertiesForKeys: nil
    )
    let corruptBackups = dirEntries.filter { $0.lastPathComponent.hasPrefix("outbox-manifest.corrupt-") }
    #expect(corruptBackups.count == 1)
    #expect(try Data(contentsOf: try #require(corruptBackups.first)) == corruptBytes)

    // 恢复后可正常暂存文件，且 segment 按 eventID 去重并限制上限 50 条。
    let now = Date(timeIntervalSince1970: 1_766_044_800)
    let sessionID = UUID()
    let (_, fileURL) = try await store.stageFile(
        data: Data("sample-mtrace".utf8),
        fileExtension: "mtrace.jsonl",
        kind: ConnectivityKeys.mtraceFileKind,
        sessionID: sessionID,
        now: now
    )
    #expect(FileManager.default.fileExists(atPath: fileURL.path))
    #expect(await store.pendingFiles().count == 1)

    var allEventIDs: [UUID] = []
    for index in 0..<55 {
        let id = UUID()
        allEventIDs.append(id)
        try await store.enqueueSegment(
            eventID: id,
            rawData: Data("seg-\(index)".utf8),
            now: now.addingTimeInterval(TimeInterval(index))
        )
    }
    // 重复写入最后一条 eventID，应自动去重不增条数。
    try await store.enqueueSegment(
        eventID: try #require(allEventIDs.last),
        rawData: Data("seg-dup".utf8),
        now: now.addingTimeInterval(100)
    )

    let persistedSegments = await store.pendingSegments()
    #expect(persistedSegments.count == WatchOutboxStore.maxPendingSegments)
    #expect(persistedSegments.first?.eventID == allEventIDs[5])
    #expect(persistedSegments.last?.eventID == allEventIDs[54])
}

@Test func watchOutboxDoesNotStrandDueRetryOnUnrelatedFinishAndHandlesRelocatedURLs() async throws {
    let outboxFolder = FileManager.default.temporaryDirectory
        .appending(path: "lymma-outbox-p1-\(UUID().uuidString)", directoryHint: .isDirectory)
        .appending(path: "outbox", directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: outboxFolder.deletingLastPathComponent()) }

    let t0 = Date(timeIntervalSince1970: 1_766_044_800)
    let clock = OutboxTestClock(t0)
    let outbox = WatchOutboxStore(folder: outboxFolder)
    let transport = OutboxMockTransport()
    transport.configure(isSupported: true, isActivated: true, isReachable: true)
    let adapter = WatchConnectivityAdapter(
        transport: transport,
        outboxStore: outbox,
        clock: { clock.now() }
    )
    await adapter.activate()

    let sessionID = UUID()
    let dataA = try makeSampleRouteData(sessionID: sessionID)
    let dataB = try makeSampleRouteData(sessionID: sessionID)

    let urlA = try #require(
        await adapter.stageAndTransferAuxiliaryFile(
            data: dataA,
            fileExtension: "lwr1",
            kind: ConnectivityKeys.routeFileKind,
            sessionID: sessionID
        )
    )
    let urlB = try #require(
        await adapter.stageAndTransferAuxiliaryFile(
            data: dataB,
            fileExtension: "lwr1",
            kind: ConnectivityKeys.routeFileKind,
            sessionID: sessionID
        )
    )
    #expect(transport.transferredFiles.count == 2)

    // 文件 A 失败进入 2 秒退避（nextRetryAt = t0 + 2.0s）。
    transport.simulate(.didFinishFileTransfer(fileURL: urlA, errorDescription: "temp-offline"))
    await adapter.waitUntilIdle()

    // 时钟越过 A 的退避到期时间（t0 + 2.1s），此时无关文件 B 以迁移后的沙盒路径回调完成 ->
    // A 必须立即被补发而非搁浅，B 必须被正确清理。
    clock.advance(by: 2.1)
    let relocatedURLB = URL(fileURLWithPath: "/private/var/mobile/Containers/Data/Application/OLD-UUID/Library/Application Support/training/outbox/\(urlB.lastPathComponent)")
    transport.simulate(.didFinishFileTransfer(fileURL: relocatedURLB, errorDescription: nil))
    await adapter.waitUntilIdle()

    #expect(!FileManager.default.fileExists(atPath: urlB.path))
    #expect(transport.transferredFiles.count == 3)
    #expect(transport.transferredFiles.last?.url.lastPathComponent == urlA.lastPathComponent)

    // A 经由 /private 前缀变体路径完成回调 -> 清理磁盘与清单。
    let altPathA = urlA.path.hasPrefix("/private/")
        ? URL(fileURLWithPath: String(urlA.path.dropFirst("/private".count)))
        : URL(fileURLWithPath: "/private" + urlA.path)
    transport.simulate(.didFinishFileTransfer(fileURL: altPathA, errorDescription: nil))
    await adapter.waitUntilIdle()
    #expect(!FileManager.default.fileExists(atPath: urlA.path))
    #expect(await outbox.pendingFiles().isEmpty)
}
