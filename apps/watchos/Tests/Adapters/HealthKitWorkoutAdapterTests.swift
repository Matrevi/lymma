import Foundation
import Testing
import TrainingCore
@testable import LymmaWatch

// MARK: - Deterministic Test Doubles

final class MockWorkoutDriver: WatchWorkoutDriver, @unchecked Sendable {
    private let lock = NSLock()
    private var _eventHandler: (@Sendable (WatchWorkoutDriverEvent) -> Void)?
    private var _authStatus: WatchWorkoutAuthStatus = .authorized
    private var _startFailure: TrainingFailure?
    private var _finishError: TrainingFailure?
    private var _finishWorkoutUUID = UUID()
    private var _recoveryResult: WatchWorkoutRecoveryResult = .none
    private var _verifiedUUIDs = Set<UUID>()

    private var _authRequestCount = 0
    private var _startCallCount = 0
    private var _pauseCallCount = 0
    private var _resumeCallCount = 0
    private var _finishCallCount = 0
    private var _recoverCallCount = 0

    private var _holdFinishUntilReleased = false
    private var _finishEnterContinuation: CheckedContinuation<Void, Never>?
    private var _finishReleaseContinuation: CheckedContinuation<Void, Never>?

    private var _holdRecoverUntilReleased = false
    private var _recoverEnterContinuation: CheckedContinuation<Void, Never>?
    private var _recoverReleaseContinuation: CheckedContinuation<Void, Never>?

    var authRequestCount: Int { lock.lock(); defer { lock.unlock() }; return _authRequestCount }
    var startCallCount: Int { lock.lock(); defer { lock.unlock() }; return _startCallCount }
    var pauseCallCount: Int { lock.lock(); defer { lock.unlock() }; return _pauseCallCount }
    var resumeCallCount: Int { lock.lock(); defer { lock.unlock() }; return _resumeCallCount }
    var finishCallCount: Int { lock.lock(); defer { lock.unlock() }; return _finishCallCount }
    var recoverCallCount: Int { lock.lock(); defer { lock.unlock() }; return _recoverCallCount }

    func configure(
        authStatus: WatchWorkoutAuthStatus? = nil,
        startFailure: TrainingFailure? = nil,
        finishError: TrainingFailure? = nil,
        finishWorkoutUUID: UUID? = nil,
        recoveryResult: WatchWorkoutRecoveryResult? = nil,
        verifiedUUIDs: Set<UUID>? = nil,
        holdFinishUntilReleased: Bool? = nil,
        holdRecoverUntilReleased: Bool? = nil
    ) {
        lock.lock()
        if let authStatus { _authStatus = authStatus }
        if let startFailure { _startFailure = startFailure }
        if let finishError { _finishError = finishError }
        if let finishWorkoutUUID { _finishWorkoutUUID = finishWorkoutUUID }
        if let recoveryResult { _recoveryResult = recoveryResult }
        if let verifiedUUIDs { _verifiedUUIDs = verifiedUUIDs }
        if let holdFinishUntilReleased { _holdFinishUntilReleased = holdFinishUntilReleased }
        if let holdRecoverUntilReleased { _holdRecoverUntilReleased = holdRecoverUntilReleased }
        lock.unlock()
    }

    func waitUntilFinishEntered() async {
        await withCheckedContinuation { continuation in
            let alreadyEntered = lock.withLock { () -> Bool in
                if _finishCallCount > 0 {
                    return true
                }
                _finishEnterContinuation = continuation
                return false
            }
            if alreadyEntered {
                continuation.resume()
            }
        }
    }

    func releaseFinish() {
        let cont = lock.withLock { () -> CheckedContinuation<Void, Never>? in
            _holdFinishUntilReleased = false
            let pending = _finishReleaseContinuation
            _finishReleaseContinuation = nil
            return pending
        }
        cont?.resume()
    }

    func waitUntilRecoverEntered() async {
        await withCheckedContinuation { continuation in
            let alreadyEntered = lock.withLock { () -> Bool in
                if _recoverCallCount > 0 {
                    return true
                }
                _recoverEnterContinuation = continuation
                return false
            }
            if alreadyEntered {
                continuation.resume()
            }
        }
    }

    func releaseRecover() {
        let cont = lock.withLock { () -> CheckedContinuation<Void, Never>? in
            _holdRecoverUntilReleased = false
            let pending = _recoverReleaseContinuation
            _recoverReleaseContinuation = nil
            return pending
        }
        cont?.resume()
    }

    func simulate(_ event: WatchWorkoutDriverEvent) {
        let handler = lock.withLock { _eventHandler }
        handler?(event)
    }

    func setEventHandler(_ handler: @escaping @Sendable (WatchWorkoutDriverEvent) -> Void) {
        lock.withLock {
            _eventHandler = handler
        }
    }

    func requestStrengthAuthorization() async -> WatchWorkoutAuthStatus {
        lock.withLock {
            _authRequestCount += 1
            return _authStatus
        }
    }

    func startStrengthSession(
        configuration: WorkoutLaunchConfig,
        startDate: Date
    ) async throws(TrainingFailure) {
        let failure = lock.withLock { () -> TrainingFailure? in
            _startCallCount += 1
            return _startFailure
        }
        if let failure {
            throw failure
        }
    }

    func pauseSession() async {
        lock.withLock { _pauseCallCount += 1 }
    }

    func resumeSession() async {
        lock.withLock { _resumeCallCount += 1 }
    }

    func finishAndSaveSession(endDate: Date) async throws(TrainingFailure) -> UUID {
        let (shouldHold, enterCont) = lock.withLock { () -> (Bool, CheckedContinuation<Void, Never>?) in
            _finishCallCount += 1
            let cont = _finishEnterContinuation
            _finishEnterContinuation = nil
            return (_holdFinishUntilReleased, cont)
        }

        enterCont?.resume()

        if shouldHold {
            await withCheckedContinuation { continuation in
                let canResumeImmediately = lock.withLock { () -> Bool in
                    if !_holdFinishUntilReleased {
                        return true
                    }
                    _finishReleaseContinuation = continuation
                    return false
                }
                if canResumeImmediately {
                    continuation.resume()
                }
            }
        }

        let (error, uuid) = lock.withLock { (_finishError, _finishWorkoutUUID) }
        if let error {
            throw error
        }
        return uuid
    }

    func recoverActiveSession() async -> WatchWorkoutRecoveryResult {
        let (shouldHold, enterCont) = lock.withLock { () -> (Bool, CheckedContinuation<Void, Never>?) in
            _recoverCallCount += 1
            let cont = _recoverEnterContinuation
            _recoverEnterContinuation = nil
            return (_holdRecoverUntilReleased, cont)
        }

        enterCont?.resume()

        if shouldHold {
            await withCheckedContinuation { continuation in
                let canResumeImmediately = lock.withLock { () -> Bool in
                    if !_holdRecoverUntilReleased {
                        return true
                    }
                    _recoverReleaseContinuation = continuation
                    return false
                }
                if canResumeImmediately {
                    continuation.resume()
                }
            }
        }

        return lock.withLock { _recoveryResult }
    }

    func verifyWorkoutExists(uuid: UUID) async -> Bool {
        lock.withLock { _verifiedUUIDs.contains(uuid) }
    }
}

final class MockWristMotionSampler: WristMotionSampling, @unchecked Sendable {
    private let lock = NSLock()
    private var _wearSide: WearWristSide = .left
    private var _isRunning = false
    private var _startCount = 0
    private var _stopCount = 0
    private var _flushCount = 0
    private var _resetCount = 0
    private var _transportDropCount = 0
    private var _degradeToUnavailable = false
    private var _pendingFlushPacket: WristTelemetryPacket?
    private var _onPacket: (@Sendable (WristTelemetryPacket) -> Void)?
    private var _onSummary: (@Sendable (WristTelemetrySummary) -> Void)?

    var wearSide: WearWristSide { lock.lock(); defer { lock.unlock() }; return _wearSide }
    var isRunning: Bool { lock.lock(); defer { lock.unlock() }; return _isRunning }
    var startCount: Int { lock.lock(); defer { lock.unlock() }; return _startCount }
    var stopCount: Int { lock.lock(); defer { lock.unlock() }; return _stopCount }
    var flushCount: Int { lock.lock(); defer { lock.unlock() }; return _flushCount }

    func configure(
        wearSide: WearWristSide? = nil,
        degradeToUnavailable: Bool? = nil,
        pendingFlushPacket: WristTelemetryPacket? = nil
    ) {
        lock.lock()
        if let wearSide { _wearSide = wearSide }
        if let degradeToUnavailable { _degradeToUnavailable = degradeToUnavailable }
        if let pendingFlushPacket { _pendingFlushPacket = pendingFlushPacket }
        lock.unlock()
    }

    func start(
        sessionID: UUID,
        onPacket: @escaping @Sendable (WristTelemetryPacket) -> Void,
        onSummary: @escaping @Sendable (WristTelemetrySummary) -> Void
    ) {
        lock.lock()
        _startCount += 1
        _onPacket = onPacket
        _onSummary = onSummary
        let degraded = _degradeToUnavailable
        _isRunning = !degraded
        lock.unlock()

        if degraded {
            onSummary(.unavailable)
        }
    }

    func stop() {
        lock.lock()
        _stopCount += 1
        _isRunning = false
        lock.unlock()
    }

    func flushPendingBatch() -> WristTelemetryPacket? {
        lock.lock()
        _flushCount += 1
        let packet = _pendingFlushPacket
        _pendingFlushPacket = nil
        lock.unlock()
        return packet
    }

    func recordTransportDrop() {
        lock.lock()
        _transportDropCount += 1
        lock.unlock()
    }

    func resetSession() {
        lock.lock()
        _resetCount += 1
        _isRunning = false
        lock.unlock()
    }
}

private final class StepClock: @unchecked Sendable {
    private let lock = NSLock()
    private var date: Date
    private var instant: ContinuousClock.Instant

    init(date: Date = Date(timeIntervalSince1970: 1_766_044_800)) {
        self.date = date
        self.instant = ContinuousClock.now
    }

    func nowDate() -> Date {
        lock.lock(); defer { lock.unlock() }
        return date
    }

    func nowInstant() -> ContinuousClock.Instant {
        lock.lock(); defer { lock.unlock() }
        return instant
    }

    func advance(seconds: Int) {
        lock.lock()
        date = date.addingTimeInterval(TimeInterval(seconds))
        instant = instant.advanced(by: .seconds(seconds))
        lock.unlock()
    }
}

private func makeAdapterHarness() -> (
    folder: URL,
    store: WorkoutReceiptStore,
    driver: MockWorkoutDriver,
    sampler: MockWristMotionSampler,
    transport: MockWatchSessionTransport,
    connectivity: WatchConnectivityAdapter,
    clock: StepClock,
    adapter: HealthKitWorkoutAdapter
) {
    let folder = FileManager.default.temporaryDirectory
        .appending(path: "lymma-hk-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
    let store = WorkoutReceiptStore(folder: folder)
    let driver = MockWorkoutDriver()
    let sampler = MockWristMotionSampler()
    let clock = StepClock()
    let transport = MockWatchSessionTransport()
    let connectivity = WatchConnectivityAdapter(transport: transport, clock: { clock.nowDate() })
    let adapter = HealthKitWorkoutAdapter(
        driver: driver,
        sampler: sampler,
        receiptStore: store,
        connectivity: connectivity,
        now: { clock.nowDate() },
        nowInstant: { clock.nowInstant() }
    )
    return (folder, store, driver, sampler, transport, connectivity, clock, adapter)
}

private func currentSnapshot(_ adapter: HealthKitWorkoutAdapter) async throws -> WorkoutSnapshot {
    var iter = await adapter.snapshots().makeAsyncIterator()
    return try #require(await iter.next())
}

private func currentExtras(_ adapter: HealthKitWorkoutAdapter) async throws -> WatchWorkoutExtras {
    var iter = await adapter.extrasSnapshots().makeAsyncIterator()
    return try #require(await iter.next())
}

private func installPhoneConfirmReply(
    on transport: MockWatchSessionTransport,
    ok: Bool,
    errorCode: String? = nil,
    clock: StepClock
) {
    transport.setControlResponder { raw in
        guard let command = try? WatchControlCommand.decode(raw) else {
            return .failure(TrainingFailure.invalidInput)
        }
        let targetSessionID: UUID?
        switch command {
        case .confirmLink(let handshake), .proposeLink(let handshake):
            targetSessionID = handshake.sessionID
        default:
            targetSessionID = nil
        }
        let reply = WatchControlReply(
            ok: ok,
            sessionID: targetSessionID,
            phaseRaw: WorkoutPhase.running.phaseRaw,
            elapsedMs: 0,
            isPaused: false,
            linkedSessionID: ok ? targetSessionID : nil,
            errorCode: errorCode,
            repliedAtUnixMs: Int64(clock.nowDate().timeIntervalSince1970 * 1000)
        )
        return (try? reply.encoded()).map(Result.success) ?? .failure(TrainingFailure.invalidInput)
    }
}

// MARK: - Tests

@Test func lazyAuthDoesNotPromptOnInitOrStreamSubscribe() async throws {
    let h = makeAdapterHarness()
    defer { try? FileManager.default.removeItem(at: h.folder) }

    #expect(h.driver.authRequestCount == 0)
    #expect(h.driver.startCallCount == 0)
    #expect(h.sampler.startCount == 0)

    let snap = try await currentSnapshot(h.adapter)
    let extras = try await currentExtras(h.adapter)
    #expect(snap.phase == .idle)
    #expect(snap.heartRateBPM == nil && snap.activeKcal == nil)
    #expect(extras.telemetrySummary == .unavailable)
    #expect(h.driver.authRequestCount == 0)
    #expect(h.sampler.startCount == 0)
}

@Test func deniedWorkoutWriteTransitionsToFailedDeniedWithFallbackMessage() async throws {
    let h = makeAdapterHarness()
    defer { try? FileManager.default.removeItem(at: h.folder) }

    h.driver.configure(authStatus: .denied)
    await h.adapter.startStrength()

    let snap = try await currentSnapshot(h.adapter)
    let extras = try await currentExtras(h.adapter)
    #expect(snap.phase == .failed(.denied))
    #expect(extras.healthSaveMessage == "未获 Apple 健康写入权限，可在 iPhone 手记一组")
    #expect(h.driver.startCallCount == 0)
    #expect(h.sampler.startCount == 0)
}

@Test func nilHeartRateAndActiveKcalArePreservedNeverZero() async throws {
    let h = makeAdapterHarness()
    defer { try? FileManager.default.removeItem(at: h.folder) }

    await h.adapter.startStrength()
    let initial = try await currentSnapshot(h.adapter)
    #expect(initial.phase == .running)
    #expect(initial.heartRateBPM == nil)
    #expect(initial.activeKcal == nil)

    // 仅心率有样本时，activeKcal 保持 nil（绝不填 0）。
    h.driver.simulate(.metricsUpdated(heartRateBPM: 132, activeKcal: nil))
    var gotHR = false
    for _ in 0..<20 {
        let snap = try await currentSnapshot(h.adapter)
        if snap.heartRateBPM == 132 {
            #expect(snap.activeKcal == nil)
            gotHR = true
            break
        }
        try await Task.sleep(for: .milliseconds(5))
    }
    #expect(gotHR)
}

@Test func pauseStopsMotionSamplerAndFreezesElapsedTimeUntilResume() async throws {
    let h = makeAdapterHarness()
    defer { try? FileManager.default.removeItem(at: h.folder) }

    await h.adapter.startStrength()
    #expect(h.sampler.isRunning == true)
    #expect(h.sampler.startCount == 1)

    // 运行 12 秒
    h.clock.advance(seconds: 12)
    await h.adapter.pause()

    // 暂停必须立即停止腕部采样（D05）
    #expect(h.sampler.isRunning == false)
    #expect(h.sampler.stopCount >= 1)
    #expect(h.driver.pauseCallCount == 1)

    let pausedSnap = try await currentSnapshot(h.adapter)
    #expect(pausedSnap.phase == .paused)
    #expect(pausedSnap.elapsedMs == 12_000)

    // 暂停期间经过 45 秒，有效训练时长冻结不变。
    h.clock.advance(seconds: 45)
    let stillPaused = try await currentSnapshot(h.adapter)
    #expect(stillPaused.elapsedMs == 12_000)

    // 恢复训练并再运行 8 秒 -> 总有效时长 = 20 秒（不含 45 秒暂停）。
    await h.adapter.resume()
    #expect(h.sampler.isRunning == true)
    #expect(h.sampler.startCount == 2)
    #expect(h.driver.resumeCallCount == 1)

    h.clock.advance(seconds: 8)
    let resumedSnap = try await currentSnapshot(h.adapter)
    #expect(resumedSnap.phase == .running)
    #expect(resumedSnap.elapsedMs == 20_000)
}

@Test func duplicateConcurrentFinishAndSaveWritesAtMostOneWorkout() async throws {
    let h = makeAdapterHarness()
    defer { try? FileManager.default.removeItem(at: h.folder) }

    let savedHKUUID = UUID()
    h.driver.configure(finishWorkoutUUID: savedHKUUID, holdFinishUntilReleased: true)

    await h.adapter.startStrength()
    h.clock.advance(seconds: 30)

    let firstFinish = Task { await h.adapter.finishAndSave() }
    await h.driver.waitUntilFinishEntered()

    // 此时处于 .ending，第二次并发结束必须被忽略。
    let midSnap = try await currentSnapshot(h.adapter)
    #expect(midSnap.phase == .ending)
    #expect(h.sampler.isRunning == false)

    await h.adapter.finishAndSave()
    h.driver.releaseFinish()
    await firstFinish.value

    // 已进入 .saved 后再次调用也必须忽略。
    await h.adapter.finishAndSave()

    let finalSnap = try await currentSnapshot(h.adapter)
    #expect(finalSnap.phase == .saved)
    #expect(h.driver.finishCallCount == 1)

    // 本机 receipt.json 持久化了 hkWorkoutUUID 且清除 endingIntent。
    let persisted = try await h.store.load()
    #expect(persisted.hkWorkoutUUID == savedHKUUID)
    #expect(persisted.endingIntent == false)
    #expect(persisted.activeSessionID == nil)
}

@Test func saveFailureDoesNotEnterSavedAndPreservesReceiptForVerification() async throws {
    let h = makeAdapterHarness()
    defer { try? FileManager.default.removeItem(at: h.folder) }

    h.driver.configure(finishError: .saveFailed)
    await h.adapter.startStrength()
    let activeID = try #require(try await currentSnapshot(h.adapter).sessionID)

    await h.adapter.finishAndSave()

    let snap = try await currentSnapshot(h.adapter)
    let extras = try await currentExtras(h.adapter)
    #expect(snap.phase == .failed(.saveFailed))
    #expect(extras.healthSaveMessage == HealthKitWorkoutAdapter.saveFailedMessage)
    #expect(h.sampler.isRunning == false)

    let persisted = try await h.store.load()
    #expect(persisted.activeSessionID == activeID)
    #expect(persisted.endingIntent == true)
    #expect(persisted.hkWorkoutUUID == nil)
}

@Test func crashRecoveryWithUnverifiedReceiptEntersInterruptedWithoutCreatingSecondWorkout() async throws {
    let h = makeAdapterHarness()
    defer { try? FileManager.default.removeItem(at: h.folder) }

    // 模拟上次强杀残留未核实收据（有 activeSessionID + endingIntent == true，无已核实 HK 记录）。
    let previousSessionID = UUID()
    let unfinished = WorkoutReceipt(
        activeSessionID: previousSessionID,
        startedAtUTC: h.clock.nowDate().addingTimeInterval(-600),
        endingIntent: true,
        hkWorkoutUUID: nil,
        syncLedger: WatchSyncLedger()
    )
    try await h.store.save(unfinished)
    h.driver.configure(recoveryResult: WatchWorkoutRecoveryResult.none)

    await h.adapter.recoverIfNeeded()

    let snap = try await currentSnapshot(h.adapter)
    let extras = try await currentExtras(h.adapter)
    #expect(snap.phase == .interrupted)
    #expect(snap.sessionID == previousSessionID)
    #expect(extras.healthSaveMessage == "上次训练状态待核对，请先检查 Apple 健康")
    #expect(h.driver.startCallCount == 0)

    // 处于未核实中断态时，直接调用 startStrength 不会自动建第二条训练；需先显式 dismissTerminalState。
    await h.adapter.startStrength()
    #expect(h.driver.startCallCount == 0)
    #expect(try await currentSnapshot(h.adapter).phase == .interrupted)
}

@Test func crashRecoveryWithCorruptReceiptEntersDamagedStoreWithoutOverwriting() async throws {
    let h = makeAdapterHarness()
    defer { try? FileManager.default.removeItem(at: h.folder) }

    try FileManager.default.createDirectory(at: h.folder, withIntermediateDirectories: true)
    let corruptBytes = Data("not-valid-json".utf8)
    try corruptBytes.write(to: h.store.receiptFileURL)

    await h.adapter.recoverIfNeeded()
    #expect(try await currentSnapshot(h.adapter).phase == .failed(.damagedStore))

    await h.adapter.dismissTerminalState()
    #expect(try await currentSnapshot(h.adapter).phase == .idle)
    #expect(try Data(contentsOf: h.store.receiptFileURL) == corruptBytes)
}

@Test func motionUnavailableDegradesGracefullyAndDoesNotBlockFinish() async throws {
    let h = makeAdapterHarness()
    defer { try? FileManager.default.removeItem(at: h.folder) }

    h.sampler.configure(degradeToUnavailable: true)
    await h.adapter.startStrength()

    let extras = try await currentExtras(h.adapter)
    #expect(extras.telemetrySummary == .unavailable)
    #expect(extras.telemetrySummary.actualRateHz == nil)
    #expect(extras.telemetrySummary.currentAngularVelocityDegPerSec == nil)

    await h.adapter.finishAndSave()
    #expect(try await currentSnapshot(h.adapter).phase == .saved)
    #expect(h.driver.finishCallCount == 1)
}

@Test func explicitLinkConfirmationDeclineAndRestSkipExtend() async throws {
    let h = makeAdapterHarness()
    defer { try? FileManager.default.removeItem(at: h.folder) }

    await h.connectivity.activate()
    await h.adapter.startStrength()

    // 收到手机 proposeLink 后进入 pendingConfirmation，绝不自动认领。
    let phoneSessionID = UUID()
    let proposal = SessionHandshake(
        sessionID: phoneSessionID,
        initiator: .phone,
        issuedAtUTC: h.clock.nowDate(),
        senderClockUnixMs: Int64(h.clock.nowDate().timeIntervalSince1970 * 1000)
    )
    let proposeReply = await h.adapter.handleControlCommand(.proposeLink(proposal))
    #expect(proposeReply.ok == true)
    #expect(proposeReply.linkedSessionID == nil)
    #expect(try await currentExtras(h.adapter).linkState == .pendingConfirmation(proposal))

    // 拒绝提议回到 unlinked。
    await h.adapter.declineLinkProposal(proposal)
    #expect(try await currentExtras(h.adapter).linkState == .unlinked)

    // 再次提议并由用户显式确认关联（需手机回复 ok: true 才提交 .linked）。
    installPhoneConfirmReply(on: h.transport, ok: true, clock: h.clock)
    _ = await h.adapter.handleControlCommand(.proposeLink(proposal))
    await h.adapter.acceptLinkProposal(proposal)
    let linkedExtras = try await currentExtras(h.adapter)
    #expect(linkedExtras.linkState == .linked(sessionID: phoneSessionID, clockOffsetMs: 0))

    // 接收已关联会话的 setConfirmed 带 60 秒休息，测试 extendRest(+30s) 与 skipRest()。
    let restEnd = h.clock.nowDate().addingTimeInterval(60)
    let confirmEvent = try SyncEnvelope(
        sessionID: phoneSessionID,
        source: .phone,
        sequence: 1,
        elapsedMs: 10_000,
        recordedAtUTC: h.clock.nowDate(),
        payload: .setConfirmed(try TrainingEvent.Confirmation(
            setID: UUID(),
            revision: 1,
            exerciseID: "bodyweight-squat",
            exerciseVersion: 1,
            confirmedReps: 10,
            restUntilUTC: restEnd
        ))
    )
    let ack = await h.adapter.handleIncomingEventData(try confirmEvent.encoded())
    #expect(ack != nil)

    let withRest = try await currentSnapshot(h.adapter)
    #expect(withRest.lastConfirmedReps == 10)
    #expect(withRest.restUntil == restEnd)

    let controlCountBeforeRestActions = h.transport.sentControls.count
    await h.adapter.extendRest(by: 30)
    let extended = try await currentSnapshot(h.adapter)
    #expect(extended.restUntil == restEnd.addingTimeInterval(30))

    await h.adapter.skipRest()
    let skipped = try await currentSnapshot(h.adapter)
    #expect(skipped.restUntil == nil)
    // 表端本地调整休息仅同步 context mirror，不再向手机发送会被拒绝为 unsupportedDirection 的指令。
    #expect(h.transport.sentControls.count == controlCountBeforeRestActions)
}

@Test func closingSnapshotObserverNeverFinishesWorkoutAndPreemptionStopsSampler() async throws {
    let h = makeAdapterHarness()
    defer { try? FileManager.default.removeItem(at: h.folder) }

    await h.adapter.startStrength()

    // 订阅并立即释放观察者流，训练必须保持运行且不触发 finishAndSave。
    do {
        var iter = await h.adapter.snapshots().makeAsyncIterator()
        let snap = try #require(await iter.next())
        #expect(snap.phase == .running)
    }
    try await Task.sleep(for: .milliseconds(20))
    #expect(h.driver.finishCallCount == 0)
    #expect(try await currentSnapshot(h.adapter).phase == .running)

    // 模拟系统抢占中断：必须立即停采并转入 .interrupted，同时保留收据。
    h.driver.simulate(.failed("preemptedByOtherWorkout"))
    var becameInterrupted = false
    for _ in 0..<20 {
        if try await currentSnapshot(h.adapter).phase == .interrupted {
            becameInterrupted = true
            break
        }
        try await Task.sleep(for: .milliseconds(5))
    }
    #expect(becameInterrupted)
    #expect(h.sampler.isRunning == false)
    let persisted = try await h.store.load()
    #expect(persisted.activeSessionID != nil)
}

private final class SamplerCaptureBox: @unchecked Sendable {
    private let lock = NSLock()
    private var _packets: [WristTelemetryPacket] = []
    private var _summary: WristTelemetrySummary = .unavailable

    func append(_ packet: WristTelemetryPacket) {
        lock.withLock { _packets.append(packet) }
    }

    func setSummary(_ summary: WristTelemetrySummary) {
        lock.withLock { _summary = summary }
    }

    func snapshot() -> ([WristTelemetryPacket], WristTelemetrySummary) {
        lock.withLock { (_packets, _summary) }
    }
}

@Test func coreMotionSamplerBatches576BytePacketsAndStopsImmediately() throws {
    let capture = SamplerCaptureBox()

    let sampler = CoreMotionWristSampler(
        orientationProvider: { (.left, true) },
        uptimeProvider: { 100.0 },
        availabilityOverride: true
    )
    let sessionID = UUID()
    sampler.start(
        sessionID: sessionID,
        onPacket: { packet in
            capture.append(packet)
        },
        onSummary: { summary in
            capture.setSummary(summary)
        }
    )

    // 注入 10 条 50 Hz（每 20 ms 一条）原始采样 -> 触发 1 包 576 B `LWM1`。
    for idx in 0..<10 {
        sampler.ingestRawSample(
            timestampSeconds: 100.0 + Double(idx) * 0.02,
            qx: 0, qy: 0, qz: 0, qw: 1,
            rotRadX: Double.pi, rotRadY: 0, rotRadZ: 0,
            accX: 0.25, accY: -0.1, accZ: 0.05,
            gravityX: 0, gravityY: 0, gravityZ: -1.0
        )
    }

    let (packetsAfter10, summaryAfter10) = capture.snapshot()

    #expect(packetsAfter10.count == 1)
    let firstPacket = try #require(packetsAfter10.first)
    #expect(firstPacket.samples.count == 10)
    #expect(firstPacket.flags.contains(.wristLeft))
    #expect(firstPacket.flags.contains(.crownTowardHand))
    #expect(firstPacket.flags.contains(.calibrated))
    #expect(abs(firstPacket.samples[0].rx - 180.0) < 0.01)
    #expect(abs(firstPacket.samples[0].ax - 0.25) < 0.001)
    let wireData = try firstPacket.encoded()
    #expect(wireData.count == WristTelemetryPacket.wireByteCount)
    #expect(summaryAfter10.sampleCount == 10)

    // 再注入 3 条，随后 flushPendingBatch() 同步刷出尾批 3 条采样。
    for idx in 10..<13 {
        sampler.ingestRawSample(
            timestampSeconds: 100.0 + Double(idx) * 0.02,
            qx: 0, qy: 0, qz: 0, qw: 1,
            rotRadX: 0.5, rotRadY: 0, rotRadZ: 0,
            accX: 0, accY: 0, accZ: 0,
            gravityX: 0, gravityY: 0, gravityZ: -1.0
        )
    }
    let tailPacket = try #require(sampler.flushPendingBatch())
    #expect(tailPacket.samples.count == 3)
    #expect(tailPacket.sequence == 2)
    #expect(try tailPacket.encoded().count == WristTelemetryPacket.wireByteCount)

    // stop() 后再注入样本必须被立即丢弃。
    sampler.stop()
    sampler.ingestRawSample(
        timestampSeconds: 101.0,
        qx: 0, qy: 0, qz: 0, qw: 1,
        rotRadX: 1, rotRadY: 0, rotRadZ: 0,
        accX: 0, accY: 0, accZ: 0,
        gravityX: 0, gravityY: 0, gravityZ: -1.0
    )
    #expect(sampler.flushPendingBatch() == nil)
}

@Test func concurrentRecoverAndStartStrengthWithUnverifiedReceiptEntersInterruptedWithoutOverwrite() async throws {
    let h = makeAdapterHarness()
    defer { try? FileManager.default.removeItem(at: h.folder) }

    let previousSessionID = UUID()
    let unverified = WorkoutReceipt(
        activeSessionID: previousSessionID,
        startedAtUTC: h.clock.nowDate().addingTimeInterval(-300),
        endingIntent: true,
        hkWorkoutUUID: nil,
        syncLedger: WatchSyncLedger()
    )
    try await h.store.save(unverified)
    let originalBytes = try Data(contentsOf: h.store.receiptFileURL)

    h.driver.configure(recoveryResult: WatchWorkoutRecoveryResult.none, holdRecoverUntilReleased: true)

    let recover1 = Task { await h.adapter.recoverIfNeeded() }
    await h.driver.waitUntilRecoverEntered()

    // 模拟 WatchAppDelegate 与 WorkoutView.task 并发恢复，且用户在恢复完成前点击开始。
    let recover2 = Task { await h.adapter.recoverIfNeeded() }
    let startTask = Task { await h.adapter.startStrength() }
    try await Task.sleep(for: .milliseconds(20))

    h.driver.releaseRecover()
    await recover1.value
    await recover2.value
    await startTask.value

    #expect(h.driver.recoverCallCount == 1)
    #expect(h.driver.startCallCount == 0)
    #expect(h.driver.authRequestCount == 0)
    let snap = try await currentSnapshot(h.adapter)
    let extras = try await currentExtras(h.adapter)
    #expect(snap.phase == .interrupted)
    #expect(snap.sessionID == previousSessionID)
    #expect(extras.healthSaveMessage == HealthKitWorkoutAdapter.unverifiedRecoveryMessage)
    #expect(try Data(contentsOf: h.store.receiptFileURL) == originalBytes)

    // 即使未先触发 recoverIfNeeded，直接调用 startStrength 也绝不覆盖未核实收据或建第二条训练。
    let hDirect = makeAdapterHarness()
    defer { try? FileManager.default.removeItem(at: hDirect.folder) }
    try await hDirect.store.save(unverified)
    let directOriginalBytes = try Data(contentsOf: hDirect.store.receiptFileURL)

    await hDirect.adapter.startStrength()
    #expect(hDirect.driver.startCallCount == 0)
    #expect(hDirect.driver.authRequestCount == 0)
    #expect(try await currentSnapshot(hDirect.adapter).phase == .interrupted)
    #expect(try await currentExtras(hDirect.adapter).healthSaveMessage == HealthKitWorkoutAdapter.unverifiedRecoveryMessage)
    #expect(try Data(contentsOf: hDirect.store.receiptFileURL) == directOriginalBytes)
}

@Test func acceptLinkProposalCommitsOnlyWhenPhoneRepliesOk() async throws {
    let h = makeAdapterHarness()
    defer { try? FileManager.default.removeItem(at: h.folder) }

    await h.connectivity.activate()
    await h.adapter.startStrength()

    let phoneSessionID = UUID()
    let proposal = SessionHandshake(
        sessionID: phoneSessionID,
        initiator: .phone,
        issuedAtUTC: h.clock.nowDate(),
        senderClockUnixMs: Int64(h.clock.nowDate().timeIntervalSince1970 * 1000)
    )
    let proposeReply = await h.adapter.handleControlCommand(.proposeLink(proposal))
    #expect(proposeReply.ok == true)
    #expect(try await currentExtras(h.adapter).linkState == .pendingConfirmation(proposal))

    // 1. 手机显式拒绝（ok: false）-> 保持 .pendingConfirmation，不写入收据、不显示已关联。
    installPhoneConfirmReply(on: h.transport, ok: false, errorCode: "outboxBacklogged", clock: h.clock)
    await h.adapter.acceptLinkProposal(proposal)
    let afterReject = try await currentExtras(h.adapter)
    #expect(afterReject.linkState == .pendingConfirmation(proposal))
    #expect(afterReject.healthSaveMessage == HealthKitWorkoutAdapter.linkConfirmationFailedMessage)
    #expect(try await h.store.load().syncLedger.linkedSessionID == nil)

    // 2. 手机不可达/超时（reply == nil）-> 同样保持 .pendingConfirmation。
    h.transport.configure(isReachable: false)
    await h.adapter.acceptLinkProposal(proposal)
    let afterTimeout = try await currentExtras(h.adapter)
    #expect(afterTimeout.linkState == .pendingConfirmation(proposal))
    #expect(afterTimeout.healthSaveMessage == HealthKitWorkoutAdapter.linkConfirmationFailedMessage)
    #expect(try await h.store.load().syncLedger.linkedSessionID == nil)

    // 3. 手机回复 ok: true -> 写入收据并进入 .linked。
    h.transport.configure(isReachable: true)
    installPhoneConfirmReply(on: h.transport, ok: true, clock: h.clock)
    await h.adapter.acceptLinkProposal(proposal)
    let afterConfirm = try await currentExtras(h.adapter)
    #expect(afterConfirm.linkState == .linked(sessionID: phoneSessionID, clockOffsetMs: 0))
    #expect(afterConfirm.healthSaveMessage == nil)
    #expect(try await h.store.load().syncLedger.linkedSessionID == phoneSessionID)
}

@Test func incomingConfirmLinkCannotBypassWatchConfirmationForPhoneProposal() async throws {
    let h = makeAdapterHarness()
    defer { try? FileManager.default.removeItem(at: h.folder) }

    await h.connectivity.activate()

    // 未处于运行/暂停态时，proposeLink 返回 notActive。
    let idleProposal = SessionHandshake(
        sessionID: UUID(),
        initiator: .phone,
        issuedAtUTC: h.clock.nowDate(),
        senderClockUnixMs: Int64(h.clock.nowDate().timeIntervalSince1970 * 1000)
    )
    let idleReply = await h.adapter.handleControlCommand(.proposeLink(idleProposal))
    #expect(idleReply.ok == false)
    #expect(idleReply.errorCode == "notActive")

    await h.adapter.startStrength()
    let watchSessionID = try #require(try await currentSnapshot(h.adapter).sessionID)

    // 手机发起 proposeLink 后进入 .pendingConfirmation。
    let phoneSessionID = UUID()
    let phoneProposal = SessionHandshake(
        sessionID: phoneSessionID,
        initiator: .phone,
        issuedAtUTC: h.clock.nowDate(),
        senderClockUnixMs: Int64(h.clock.nowDate().timeIntervalSince1970 * 1000)
    )
    let proposeReply = await h.adapter.handleControlCommand(.proposeLink(phoneProposal))
    #expect(proposeReply.ok == true)
    #expect(try await currentExtras(h.adapter).linkState == .pendingConfirmation(phoneProposal))

    // 手机尝试直接发送 confirmLink 绕过表端用户点击 -> 必须拒绝（confirmationRequired）。
    let bypassReply = await h.adapter.handleControlCommand(.confirmLink(phoneProposal))
    #expect(bypassReply.ok == false)
    #expect(bypassReply.errorCode == "confirmationRequired")
    #expect(try await currentExtras(h.adapter).linkState == .pendingConfirmation(phoneProposal))
    #expect(try await h.store.load().syncLedger.linkedSessionID == nil)

    // 拒绝手机提议后，手表自身发起的 sessionID 收到手机确认 confirmLink -> 正常进入 .linked。
    await h.adapter.declineLinkProposal(phoneProposal)
    let watchConfirm = SessionHandshake(
        sessionID: watchSessionID,
        initiator: .phone,
        issuedAtUTC: h.clock.nowDate(),
        senderClockUnixMs: Int64(h.clock.nowDate().timeIntervalSince1970 * 1000)
    )
    let watchConfirmReply = await h.adapter.handleControlCommand(.confirmLink(watchConfirm))
    #expect(watchConfirmReply.ok == true)
    #expect(watchConfirmReply.linkedSessionID == watchSessionID)
    #expect(try await currentExtras(h.adapter).linkState == .linked(sessionID: watchSessionID, clockOffsetMs: 0))

    // 已关联其他会话时，再收到不同 sessionID 的 proposeLink -> 拒绝（alreadyLinked）。
    let anotherProposal = SessionHandshake(
        sessionID: UUID(),
        initiator: .phone,
        issuedAtUTC: h.clock.nowDate(),
        senderClockUnixMs: Int64(h.clock.nowDate().timeIntervalSince1970 * 1000)
    )
    let alreadyLinkedReply = await h.adapter.handleControlCommand(.proposeLink(anotherProposal))
    #expect(alreadyLinkedReply.ok == false)
    #expect(alreadyLinkedReply.errorCode == "alreadyLinked")

    // 不支持的协议版本 -> 拒绝（unsupportedVersion）并持久化/发布 requiresUpgrade = true。
    let futureProposal = SessionHandshake(
        protocolVersion: 2,
        sessionID: UUID(),
        initiator: .phone,
        issuedAtUTC: h.clock.nowDate(),
        senderClockUnixMs: Int64(h.clock.nowDate().timeIntervalSince1970 * 1000)
    )
    let versionReply = await h.adapter.handleControlCommand(.proposeLink(futureProposal))
    #expect(versionReply.ok == false)
    #expect(versionReply.errorCode == "unsupportedVersion")
    #expect(try await currentExtras(h.adapter).requiresUpgrade == true)
    #expect(try await h.store.load().requiresUpgrade == true)
}

@Test func recoveredActiveSessionUsesBuilderElapsedSecondsAndFinishClearsRestMirror() async throws {
    let h = makeAdapterHarness()
    defer { try? FileManager.default.removeItem(at: h.folder) }

    await h.connectivity.activate()
    let sessionID = UUID()
    let startDate = h.clock.nowDate().addingTimeInterval(-300)
    var ledger = WatchSyncLedger()
    ledger.linkSession(sessionID)
    try await h.store.save(WorkoutReceipt(
        activeSessionID: sessionID,
        startedAtUTC: startDate,
        endingIntent: false,
        hkWorkoutUUID: nil,
        syncLedger: ledger
    ))

    // 挂钟已过去 300 秒，但 HealthKit builder 有效训练时长仅 125 秒（扣除了暂停时长）。
    h.driver.configure(
        recoveryResult: .activeSessionRecovered(
            startDate: startDate,
            elapsedSeconds: 125,
            isPaused: true
        )
    )
    await h.adapter.recoverIfNeeded()

    let recovered = try await currentSnapshot(h.adapter)
    #expect(recovered.phase == .paused)
    #expect(recovered.elapsedMs == 125_000)

    // 收到带休息倒计时的确认组，随后结束保存：ending 与 saved 镜像均不得携带陈旧 restUntilUTC。
    let restEnd = h.clock.nowDate().addingTimeInterval(60)
    let confirmEvent = try SyncEnvelope(
        sessionID: sessionID,
        source: .phone,
        sequence: 1,
        elapsedMs: 125_000,
        recordedAtUTC: h.clock.nowDate(),
        payload: .setConfirmed(try TrainingEvent.Confirmation(
            setID: UUID(),
            revision: 1,
            exerciseID: "bodyweight-squat",
            exerciseVersion: 1,
            confirmedReps: 10,
            restUntilUTC: restEnd
        ))
    )
    _ = await h.adapter.handleIncomingEventData(try confirmEvent.encoded())
    #expect(try await currentSnapshot(h.adapter).restUntil == restEnd)

    let contextCountBeforeFinish = h.transport.publishedContexts.count
    await h.adapter.finishAndSave()

    let saved = try await currentSnapshot(h.adapter)
    #expect(saved.phase == .saved)
    #expect(saved.restUntil == nil)

    let postFinishMirrors = try h.transport.publishedContexts
        .dropFirst(contextCountBeforeFinish)
        .map { try WatchContextSnapshot.decode($0) }
    #expect(postFinishMirrors.contains(where: { $0.phaseRaw == WorkoutPhase.ending.phaseRaw && $0.restUntilUTC == nil }))
    #expect(postFinishMirrors.contains(where: { $0.phaseRaw == WorkoutPhase.saved.phaseRaw && $0.restUntilUTC == nil }))
}
