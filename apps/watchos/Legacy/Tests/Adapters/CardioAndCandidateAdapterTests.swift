import CoreLocation
import Foundation
import Testing
import TrainingCore
@testable import LymmaWatch

// MARK: - Isolated Test Doubles

private final class CardioMockWorkoutDriver: WatchWorkoutDriver, @unchecked Sendable {
    private let lock = NSLock()
    private var _startedConfigurations: [WorkoutLaunchConfig] = []
    private var _finishCallCount = 0
    private var _pauseCallCount = 0
    private var _resumeCallCount = 0
    private var _attachedRouteLocationCounts: [Int] = []
    private var _finishWorkoutUUID = UUID()

    var startedConfigurations: [WorkoutLaunchConfig] {
        lock.withLock { _startedConfigurations }
    }

    var finishCallCount: Int {
        lock.withLock { _finishCallCount }
    }

    var pauseCallCount: Int {
        lock.withLock { _pauseCallCount }
    }

    var resumeCallCount: Int {
        lock.withLock { _resumeCallCount }
    }

    var attachedRouteLocationCounts: [Int] {
        lock.withLock { _attachedRouteLocationCounts }
    }

    func setEventHandler(_ handler: @escaping @Sendable (WatchWorkoutDriverEvent) -> Void) {}

    func requestStrengthAuthorization() async -> WatchWorkoutAuthStatus {
        .authorized
    }

    func startStrengthSession(
        configuration: WorkoutLaunchConfig,
        startDate: Date
    ) async throws(TrainingFailure) {
        lock.withLock {
            _startedConfigurations.append(configuration)
        }
    }

    func pauseSession() async {
        lock.withLock { _pauseCallCount += 1 }
    }

    func resumeSession() async {
        lock.withLock { _resumeCallCount += 1 }
    }

    func finishAndSaveSession(endDate: Date) async throws(TrainingFailure) -> UUID {
        try await finishAndSaveSession(endDate: endDate, routeLocations: [])
    }

    func finishAndSaveSession(
        endDate: Date,
        routeLocations: [CLLocation]
    ) async throws(TrainingFailure) -> UUID {
        lock.withLock {
            _finishCallCount += 1
            _attachedRouteLocationCounts.append(routeLocations.count)
            return _finishWorkoutUUID
        }
    }

    func recoverActiveSession() async -> WatchWorkoutRecoveryResult {
        .none
    }

    func verifyWorkoutExists(uuid: UUID) async -> Bool {
        false
    }
}

private final class ControllableMotionSampler: WristMotionSampling, @unchecked Sendable {
    private let lock = NSLock()
    private var _wearSide: WearWristSide = .left
    private var _isRunning = false
    private var _startCount = 0
    private var _stopCount = 0
    private var _activeSessionID: UUID?
    private var _nextSequence: UInt32 = 1
    private var _nextSampleIndex: UInt32 = 0
    private var _onPacket: (@Sendable (WristTelemetryPacket) -> Void)?
    private var _onSummary: (@Sendable (WristTelemetrySummary) -> Void)?

    var wearSide: WearWristSide {
        lock.withLock { _wearSide }
    }

    var isRunning: Bool {
        lock.withLock { _isRunning }
    }

    var startCount: Int {
        lock.withLock { _startCount }
    }

    var stopCount: Int {
        lock.withLock { _stopCount }
    }

    func start(
        sessionID: UUID,
        onPacket: @escaping @Sendable (WristTelemetryPacket) -> Void,
        onSummary: @escaping @Sendable (WristTelemetrySummary) -> Void
    ) {
        lock.withLock {
            _startCount += 1
            _isRunning = true
            _activeSessionID = sessionID
            _onPacket = onPacket
            _onSummary = onSummary
        }
    }

    func stop() {
        lock.withLock {
            _stopCount += 1
            _isRunning = false
        }
    }

    func flushPendingBatch() -> WristTelemetryPacket? {
        nil
    }

    func recordTransportDrop() {}

    func resetSession() {
        lock.withLock {
            _isRunning = false
            _nextSequence = 1
            _nextSampleIndex = 0
        }
    }

    /// 将合成 50 Hz 采样按每包最多 10 条拆包推送给已绑定的适配器。
    func emitSamples(_ samples: [WristMotionSample]) {
        guard !samples.isEmpty else { return }
        var packets: [WristTelemetryPacket] = []
        let callback: (@Sendable (WristTelemetryPacket) -> Void)? = lock.withLock {
            guard _isRunning, let sessionID = _activeSessionID else { return nil }
            var index = 0
            while index < samples.count {
                let end = min(samples.count, index + WristTelemetryPacket.maxSamplesPerPacket)
                let slice = Array(samples[index..<end])
                let packet = WristTelemetryPacket(
                    sessionID: sessionID,
                    sequence: _nextSequence,
                    firstSampleIndex: _nextSampleIndex,
                    flags: [.wristLeft, .calibrated],
                    requestedRateHz: 50,
                    actualRateDeciHz: 500,
                    droppedPackets: 0,
                    samples: slice
                )
                packets.append(packet)
                _nextSequence += 1
                _nextSampleIndex += UInt32(slice.count)
                index = end
            }
            return _onPacket
        }

        for packet in packets {
            callback?(packet)
        }
    }
}

private final class MockCardioRouteTracker: CardioRouteTracking, @unchecked Sendable {
    private let lock = NSLock()
    private var _startCount = 0
    private var _startedActivities: [WorkoutActivityKind] = []
    private var _pauseCount = 0
    private var _resumeCount = 0
    private var _stopCount = 0
    private var _resetCount = 0
    private var _isRunning = false
    private var _points: [RouteTrackPoint] = []
    private var _locations: [CLLocation] = []
    private var _onUpdate: (@Sendable ([RouteTrackPoint], Int?, Double?, Bool) -> Void)?

    var startCount: Int { lock.withLock { _startCount } }
    var startedActivities: [WorkoutActivityKind] { lock.withLock { _startedActivities } }
    var pauseCount: Int { lock.withLock { _pauseCount } }
    var resumeCount: Int { lock.withLock { _resumeCount } }
    var stopCount: Int { lock.withLock { _stopCount } }
    var resetCount: Int { lock.withLock { _resetCount } }
    var isRunning: Bool { lock.withLock { _isRunning } }

    func start(
        activityKind: WorkoutActivityKind,
        startDate: Date,
        onUpdate: @escaping @Sendable ([RouteTrackPoint], Int?, Double?, Bool) -> Void
    ) {
        guard activityKind.isCardio else { return }
        lock.withLock {
            _startCount += 1
            _startedActivities.append(activityKind)
            _isRunning = true
            _onUpdate = onUpdate
        }
    }

    func pause() {
        lock.withLock {
            _pauseCount += 1
            _isRunning = false
        }
    }

    func resume() {
        lock.withLock {
            _resumeCount += 1
            _isRunning = true
        }
    }

    func stopAndSnapshot() -> [RouteTrackPoint] {
        stopAndSnapshotLocations().0
    }

    func stopAndSnapshotLocations() -> ([RouteTrackPoint], [CLLocation]) {
        lock.withLock {
            _stopCount += 1
            _isRunning = false
            _onUpdate = nil
            return (_points, _locations)
        }
    }

    func reset() {
        lock.withLock {
            _resetCount += 1
            _isRunning = false
            _points = []
            _locations = []
            _onUpdate = nil
        }
    }

    func simulateUpdate(
        points: [RouteTrackPoint],
        locations: [CLLocation] = [],
        stepCount: Int?,
        cadenceStepsPerMinute: Double?,
        isLocationAvailable: Bool
    ) {
        let callback = lock.withLock { () -> (@Sendable ([RouteTrackPoint], Int?, Double?, Bool) -> Void)? in
            _points = points
            _locations = locations
            return _onUpdate
        }
        callback?(points, stepCount, cadenceStepsPerMinute, isLocationAvailable)
    }
}

private struct TransferredFileRecord: Sendable {
    let url: URL
    let metadata: [String: String]
}

private final class CardioMockTransport: WatchSessionTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var _isActivated = true
    private var _isReachable = true
    private var _transferredEvents: [Data] = []
    private var _transferredSegments: [Data] = []
    private var _transferredFiles: [TransferredFileRecord] = []
    private var _publishedContexts: [Data] = []
    private var _sentTelemetry: [Data] = []
    private var _eventHandler: (@Sendable (WatchTransportEvent) -> Void)?

    var isSupported: Bool { true }
    var isActivated: Bool { lock.withLock { _isActivated } }
    var isReachable: Bool { lock.withLock { _isReachable } }

    var transferredEvents: [Data] { lock.withLock { _transferredEvents } }
    var transferredSegments: [Data] { lock.withLock { _transferredSegments } }
    var transferredFiles: [TransferredFileRecord] { lock.withLock { _transferredFiles } }
    var publishedContexts: [Data] { lock.withLock { _publishedContexts } }
    var sentTelemetry: [Data] { lock.withLock { _sentTelemetry } }

    func setEventHandler(_ handler: @escaping @Sendable (WatchTransportEvent) -> Void) {
        lock.withLock { _eventHandler = handler }
    }

    func activate() {}

    func outstandingEventIDs() -> Set<UUID> { [] }

    func transferEventData(_ data: Data) {
        lock.withLock { _transferredEvents.append(data) }
    }

    func transferSegmentData(_ data: Data) {
        lock.withLock { _transferredSegments.append(data) }
    }

    func transferFile(_ fileURL: URL, metadata: [String: String]) {
        lock.withLock {
            _transferredFiles.append(TransferredFileRecord(url: fileURL, metadata: metadata))
        }
    }

    func updateContextMirrorData(_ data: Data) throws {
        lock.withLock { _publishedContexts.append(data) }
    }

    func sendControlData(
        _ data: Data,
        completion: @escaping @Sendable (Result<Data, any Error>) -> Void
    ) {
        completion(.failure(TrainingFailure.unavailable))
    }

    func sendTelemetryData(
        _ data: Data,
        completion: @escaping @Sendable (Bool) -> Void
    ) {
        lock.withLock { _sentTelemetry.append(data) }
        completion(true)
    }
}

private final class CardioStepClock: @unchecked Sendable {
    private let lock = NSLock()
    private var date: Date
    private var instant: ContinuousClock.Instant

    init(date: Date = Date(timeIntervalSince1970: 1_766_044_800)) {
        self.date = date
        self.instant = ContinuousClock.now
    }

    func nowDate() -> Date {
        lock.withLock { date }
    }

    func nowInstant() -> ContinuousClock.Instant {
        lock.withLock { instant }
    }

    func advance(seconds: Int) {
        lock.withLock {
            date = date.addingTimeInterval(TimeInterval(seconds))
            instant = instant.advanced(by: .seconds(seconds))
        }
    }
}

// MARK: - Helpers

private func makeCardioAdapterHarness() -> (
    folder: URL,
    store: WorkoutReceiptStore,
    driver: CardioMockWorkoutDriver,
    sampler: ControllableMotionSampler,
    routeTracker: MockCardioRouteTracker,
    transport: CardioMockTransport,
    connectivity: WatchConnectivityAdapter,
    clock: CardioStepClock,
    adapter: HealthKitWorkoutAdapter
) {
    let folder = FileManager.default.temporaryDirectory
        .appending(path: "lymma-cardio-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
    let store = WorkoutReceiptStore(folder: folder)
    let driver = CardioMockWorkoutDriver()
    let sampler = ControllableMotionSampler()
    let routeTracker = MockCardioRouteTracker()
    let clock = CardioStepClock()
    let transport = CardioMockTransport()
    let connectivity = WatchConnectivityAdapter(transport: transport, clock: { clock.nowDate() })
    let adapter = HealthKitWorkoutAdapter(
        driver: driver,
        sampler: sampler,
        receiptStore: store,
        connectivity: connectivity,
        routeTracker: routeTracker,
        now: { clock.nowDate() },
        nowInstant: { clock.nowInstant() }
    )
    return (folder, store, driver, sampler, routeTracker, transport, connectivity, clock, adapter)
}

private func currentSnapshot(_ adapter: HealthKitWorkoutAdapter) async throws -> WorkoutSnapshot {
    var iter = await adapter.snapshots().makeAsyncIterator()
    return try #require(await iter.next())
}

private func currentExtras(_ adapter: HealthKitWorkoutAdapter) async throws -> WatchWorkoutExtras {
    var iter = await adapter.extrasSnapshots().makeAsyncIterator()
    return try #require(await iter.next())
}

private func makeMotionSample(
    monotonicMs: Int64,
    rx: Float = 0,
    ry: Float = 0,
    rz: Float = 0,
    ax: Float = 0,
    ay: Float = 0,
    az: Float = 0,
    gx: Float = 0,
    gy: Float = -1.0,
    gz: Float = 0
) -> WristMotionSample {
    WristMotionSample(
        monotonicMs: monotonicMs,
        qx: 0, qy: 0, qz: 0, qw: 1,
        rx: rx, ry: ry, rz: rz,
        ax: ax, ay: ay, az: az,
        gx: gx, gy: gy, gz: gz
    )
}

/// 生成 50 Hz 合成哑铃弯举序列（先校准 15 条有效重力，再执行 `repCount` 次 T=2.0s 正弦弯举，最后可选附加静止窗口）。
private func makeBicepCurlSamples(
    startMs: Int64 = 0,
    includeCalibration: Bool = true,
    repCount: Int,
    trailingStillMs: Int64
) -> [WristMotionSample] {
    var samples: [WristMotionSample] = []
    var cursorMs = startMs

    if includeCalibration {
        for _ in 0..<15 {
            samples.append(makeMotionSample(monotonicMs: cursorMs, gy: -1.0))
            cursorMs += 20
        }
    }

    let periodSeconds = 2.0
    let waveDurationMs = Int64(Double(repCount) * periodSeconds * 1000.0)
    var waveMs: Int64 = 0
    while waveMs <= waveDurationMs {
        let sec = Double(waveMs) / 1000.0
        let rx = Float(120.0 * sin(2.0 * Double.pi * sec / periodSeconds))
        samples.append(makeMotionSample(monotonicMs: cursorMs, rx: rx, gy: -1.0))
        cursorMs += 20
        waveMs += 20
    }

    // 静止收尾，确保最后一次完整动作提交后进入静止计时。
    let totalStillSteps = Int((trailingStillMs + 100) / 20)
    for _ in 0...totalStillSteps {
        samples.append(makeMotionSample(monotonicMs: cursorMs, rx: 0, gy: -1.0))
        cursorMs += 20
    }
    return samples
}

// MARK: - Wave 2B Tests

@Test func strengthNeverStartsRouteTrackerAndCandidateNeverSetsConfirmedRepsOrRest() async throws {
    let h = makeCardioAdapterHarness()
    defer { try? FileManager.default.removeItem(at: h.folder) }

    await h.connectivity.activate()
    await h.adapter.startWorkout(
        kind: .strength,
        exerciseID: SupportedWatchCandidateExercise.dumbbell_bicep_curl.rawValue
    )

    let activeSessionID = try #require(try await currentSnapshot(h.adapter).sessionID)
    #expect(h.routeTracker.startCount == 0)
    #expect(h.sampler.startCount == 1)
    #expect(h.driver.startedConfigurations == [.forActivity(.strength)])

    // 馈入 50 Hz 合成弯举（3 次完整弯举 + 4.5s 以上连续静止）。
    let curlSamples = makeBicepCurlSamples(repCount: 3, trailingStillMs: 4_600)
    h.sampler.emitSamples(curlSamples)
    await h.adapter.drainSensorQueue()

    let snap = try await currentSnapshot(h.adapter)
    let extras = try await currentExtras(h.adapter)

    // 严格隔离：力量训练永不启动 GPS 路线追踪，也不产生 CardioMetrics。
    #expect(h.routeTracker.startCount == 0)
    #expect(extras.activityKind == .strength)
    #expect(extras.cardioMetrics == nil)

    // 候选计次到达 3 次且 4.5 s 静止后进入待核对预览。
    let candidate = try #require(extras.repCandidate)
    #expect(candidate.isCalibrated == true)
    #expect(candidate.exerciseID == SupportedWatchCandidateExercise.dumbbell_bicep_curl.rawValue)
    #expect(candidate.candidateReps == 3)
    #expect(candidate.isPendingReview == true)
    #expect(candidate.stillnessSeconds >= 4.5)

    // 严格草稿边界：表端候选绝不设置 lastConfirmedReps 或 restUntil！
    #expect(snap.lastConfirmedReps == nil)
    #expect(snap.restUntil == nil)

    // 校验最新应用上下文镜像也严格隔离：携带候选预览，但 lastConfirmedReps / restUntilUTC / distance / pace 均为 nil。
    let latestMirrorData = try #require(h.transport.publishedContexts.last)
    let latestMirror = try WatchContextSnapshot.decode(latestMirrorData)
    #expect(latestMirror.activityKind == .strength)
    #expect(latestMirror.candidateReps == 3)
    #expect(latestMirror.candidatePendingReview == true)
    #expect(latestMirror.lastConfirmedReps == nil)
    #expect(latestMirror.restUntilUTC == nil)
    #expect(latestMirror.distanceMeters == nil)
    #expect(latestMirror.paceSecondsPerKm == nil)

    // 结束保存：通过隔离通道 lymmSegment 上报 MotionSegmentSummary，绝不混入 lymmEvent，也不生成路线文件。
    await h.adapter.finishAndSave()
    #expect(try await currentSnapshot(h.adapter).phase == .saved)
    #expect(h.routeTracker.startCount == 0)
    #expect(h.transport.transferredEvents.isEmpty)
    #expect(h.transport.transferredFiles.isEmpty)
    #expect(h.transport.transferredSegments.count == 1)

    let segment = try MotionSegmentSummary.decode(try #require(h.transport.transferredSegments.first))
    #expect(segment.sessionID == activeSessionID)
    #expect(segment.exerciseID == SupportedWatchCandidateExercise.dumbbell_bicep_curl.rawValue)
    #expect(segment.candidateReps == 3)
    #expect(segment.wearSide == .left)
}

@Test func runningWorkoutTracksDistancePaceClearsPaceOnPauseAndTransfersLWR1Route() async throws {
    let h = makeCardioAdapterHarness()
    defer { try? FileManager.default.removeItem(at: h.folder) }

    await h.connectivity.activate()
    await h.adapter.startWorkout(kind: .running, exerciseID: nil)

    let activeSessionID = try #require(try await currentSnapshot(h.adapter).sessionID)
    #expect(h.routeTracker.startCount == 1)
    #expect(h.routeTracker.startedActivities == [.running])
    #expect(h.sampler.startCount == 0)
    #expect(h.driver.startedConfigurations == [.forActivity(.running)])

    // 构造 30 秒匀速向北奔跑（每秒 ~3.333 m，总计 ~100 m，配速 ~5'00"/km）。
    let metersPerDegLat = 111_194.9266
    let stepDeg = (10.0 / 3.0) / metersPerDegLat
    let baseLat = 37.7749
    let baseLon = -122.4194
    let startDate = h.clock.nowDate()

    let points: [RouteTrackPoint] = (0...30).map { sec in
        RouteTrackPoint(
            elapsedSeconds: Double(sec),
            latitude: baseLat + Double(sec) * stepDeg,
            longitude: baseLon,
            altitudeMeters: 15.0,
            horizontalAccuracyMeters: 5.0,
            speedMetersPerSecond: 3.33
        )
    }
    let rawLocations: [CLLocation] = points.map { point in
        CLLocation(
            coordinate: CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude),
            altitude: point.altitudeMeters,
            horizontalAccuracy: point.horizontalAccuracyMeters,
            verticalAccuracy: 8.0,
            course: 0,
            speed: point.speedMetersPerSecond,
            timestamp: startDate.addingTimeInterval(point.elapsedSeconds)
        )
    }

    h.clock.advance(seconds: 30)
    h.routeTracker.simulateUpdate(
        points: points,
        locations: rawLocations,
        stepCount: 90,
        cadenceStepsPerMinute: 175.0,
        isLocationAvailable: true
    )
    await h.adapter.drainSensorQueue()

    let runningExtras = try await currentExtras(h.adapter)
    #expect(runningExtras.activityKind == .running)
    #expect(runningExtras.repCandidate == nil)
    let runningCardio = try #require(runningExtras.cardioMetrics)
    #expect(runningCardio.isLocationAvailable == true)
    #expect(abs((runningCardio.distanceMeters ?? 0) - 100.0) < 1.0)
    #expect(abs((runningCardio.paceSecondsPerKm ?? 0) - 300.0) < 3.0)
    #expect(runningCardio.formattedPaceMinPerKm == "5'00\"")
    #expect(runningCardio.stepCount == 90)
    #expect(runningCardio.cadenceStepsPerMinute == 175.0)

    // 暂停：立即停止 routeTracker 并清空实时配速，保留累计距离（D05）。
    await h.adapter.pause()
    #expect(h.routeTracker.pauseCount == 1)
    #expect(h.routeTracker.isRunning == false)

    let pausedExtras = try await currentExtras(h.adapter)
    let pausedCardio = try #require(pausedExtras.cardioMetrics)
    #expect(pausedCardio.paceSecondsPerKm == nil)
    #expect(pausedCardio.formattedPaceMinPerKm == "—")
    #expect(abs((pausedCardio.distanceMeters ?? 0) - 100.0) < 1.0)

    let pausedMirror = try WatchContextSnapshot.decode(try #require(h.transport.publishedContexts.last))
    #expect(pausedMirror.isPaused == true)
    #expect(pausedMirror.activityKind == .running)
    #expect(pausedMirror.paceSecondsPerKm == nil)
    #expect(abs((pausedMirror.distanceMeters ?? 0) - 100.0) < 1.0)

    // 恢复后结束保存：编码并传输可解码的 LWR1 + LZFSE 路线文件，且向 driver 传入有效 CLLocation。
    await h.adapter.resume()
    #expect(h.routeTracker.resumeCount == 1)
    #expect(h.routeTracker.isRunning == true)

    await h.adapter.finishAndSave()
    #expect(try await currentSnapshot(h.adapter).phase == .saved)
    #expect(h.routeTracker.stopCount == 1)
    #expect(h.driver.attachedRouteLocationCounts == [points.count])
    #expect(h.transport.transferredSegments.isEmpty)
    #expect(h.transport.transferredEvents.isEmpty)
    #expect(h.transport.transferredFiles.count == 1)

    let transferred = try #require(h.transport.transferredFiles.first)
    defer { try? FileManager.default.removeItem(at: transferred.url) }
    #expect(transferred.metadata[ConnectivityKeys.fileKindKey] == ConnectivityKeys.routeFileKind)
    #expect(transferred.metadata[ConnectivityKeys.fileSessionIDKey] == activeSessionID.uuidString)

    let fileData = try Data(contentsOf: transferred.url)
    let decodedRoute = try RouteTrackCodec.decode(fileData)
    #expect(decodedRoute.sessionID == activeSessionID)
    #expect(decodedRoute.activityKind == .running)
    #expect(decodedRoute.points.count == points.count)
    #expect(abs(decodedRoute.points[0].latitude - baseLat) < 0.00001)
    #expect(abs(decodedRoute.points[30].elapsedSeconds - 30.0) < 0.01)
}

@Test func cardioLocationDeniedDegradesGracefullyAndFinishStillSaves() async throws {
    let h = makeCardioAdapterHarness()
    defer { try? FileManager.default.removeItem(at: h.folder) }

    await h.connectivity.activate()
    await h.adapter.startWorkout(kind: .walking, exerciseID: nil)

    #expect(h.routeTracker.startCount == 1)
    #expect(h.routeTracker.startedActivities == [.walking])
    #expect(h.sampler.startCount == 0)

    h.routeTracker.simulateUpdate(
        points: [],
        stepCount: nil,
        cadenceStepsPerMinute: nil,
        isLocationAvailable: false
    )
    await h.adapter.drainSensorQueue()

    let extras = try await currentExtras(h.adapter)
    let cardio = try #require(extras.cardioMetrics)
    #expect(cardio.isLocationAvailable == false)
    #expect(cardio.distanceMeters == nil)
    #expect(cardio.paceSecondsPerKm == nil)
    #expect(cardio.formattedDistanceKm == "—")
    #expect(cardio.formattedPaceMinPerKm == "—")

    await h.adapter.finishAndSave()
    #expect(try await currentSnapshot(h.adapter).phase == .saved)
    #expect(h.driver.finishCallCount == 1)
    #expect(h.transport.transferredFiles.isEmpty)
}

@Test func optInMTraceExportCreatesValidJSONLAndTransfersFile() async throws {
    let h = makeCardioAdapterHarness()
    defer { try? FileManager.default.removeItem(at: h.folder) }

    await h.connectivity.activate()
    await h.adapter.startWorkout(
        kind: .strength,
        exerciseID: SupportedWatchCandidateExercise.single_arm_dumbbell_row.rawValue
    )

    let activeSessionID = try #require(try await currentSnapshot(h.adapter).sessionID)
    let samples: [WristMotionSample] = (0..<20).map { idx in
        makeMotionSample(
            monotonicMs: Int64(idx * 20),
            rx: idx >= 15 ? 85.0 : 0.0,
            ay: idx >= 15 ? 0.12 : 0.0,
            gy: -1.0
        )
    }
    h.sampler.emitSamples(samples)
    await h.adapter.drainSensorQueue()

    // 默认绝不自动落盘或传输 mtrace 文件。
    #expect(h.transport.transferredFiles.isEmpty)

    // 显式触发 opt-in 导出：写入确定性 mtrace-v1 JSONL 并经 transferFile 发送（kind == "mtrace"）。
    let firstURL = try #require(await h.adapter.exportMTraceFile())
    defer { try? FileManager.default.removeItem(at: firstURL) }

    let secondURL = try #require(await h.adapter.exportMTraceFile())
    defer { try? FileManager.default.removeItem(at: secondURL) }

    #expect(h.transport.transferredFiles.count == 2)
    let transfer = try #require(h.transport.transferredFiles.first)
    #expect(transfer.url == firstURL)
    #expect(transfer.metadata[ConnectivityKeys.fileKindKey] == ConnectivityKeys.mtraceFileKind)
    #expect(transfer.metadata[ConnectivityKeys.fileSessionIDKey] == activeSessionID.uuidString)

    let data1 = try Data(contentsOf: firstURL)
    let data2 = try Data(contentsOf: secondURL)
    #expect(data1 == data2)

    let text = try #require(String(data: data1, encoding: .utf8))
    let lines = text.components(separatedBy: "\n")
    #expect(lines.count == 1 + samples.count)

    let header = try #require(
        try JSONSerialization.jsonObject(with: Data(lines[0].utf8)) as? [String: Any]
    )
    #expect(header["format"] as? String == "mtrace-v1")
    #expect(header["exerciseID"] as? String == SupportedWatchCandidateExercise.single_arm_dumbbell_row.rawValue)
    #expect(header["ruleVersion"] as? Int == 1)
    #expect(header["sessionID"] as? String == activeSessionID.uuidString)
    #expect(header["wearSide"] as? String == "left")
}

@Test func resetCandidateForNextSetEmitsSegmentAndCoreLocationTrackerFiltersAndPausesCleanly() async throws {
    // 1. 验证 resetCandidateForNextSet 上报 lymmSegment 并清空当组计数但保留校准状态。
    let h = makeCardioAdapterHarness()
    defer { try? FileManager.default.removeItem(at: h.folder) }

    await h.connectivity.activate()
    await h.adapter.startWorkout(
        kind: .strength,
        exerciseID: SupportedWatchCandidateExercise.dumbbell_lateral_raise.rawValue
    )
    let firstSet = makeBicepCurlSamples(repCount: 2, trailingStillMs: 500)
    h.sampler.emitSamples(firstSet)
    await h.adapter.drainSensorQueue()

    let beforeReset = try #require(try await currentExtras(h.adapter).repCandidate)
    #expect(beforeReset.isCalibrated == true)
    #expect(beforeReset.candidateReps == 2)

    await h.adapter.resetCandidateForNextSet()
    #expect(h.transport.transferredSegments.count == 1)
    #expect(h.transport.transferredEvents.isEmpty)

    let afterReset = try #require(try await currentExtras(h.adapter).repCandidate)
    #expect(afterReset.isCalibrated == true)
    #expect(afterReset.candidateReps == 0)
    #expect(afterReset.isPendingReview == false)

    // 2. 验证 CoreLocationRouteTracker 的精度过滤、暂停扣除与力量训练隔离。
    let trackerClock = CardioStepClock()
    let tracker = CoreLocationRouteTracker(now: { trackerClock.nowDate() }, enableSystemSensors: false)
    let t0 = trackerClock.nowDate()

    // 力量训练严禁启动。
    tracker.start(activityKind: .strength, startDate: t0) { _, _, _, _ in
        Issue.record("CoreLocationRouteTracker must never emit updates for .strength")
    }
    tracker.ingestLocations([
        CLLocation(
            coordinate: CLLocationCoordinate2D(latitude: 37.7749, longitude: -122.4194),
            altitude: 10,
            horizontalAccuracy: 5,
            verticalAccuracy: 5,
            timestamp: t0.addingTimeInterval(2)
        )
    ])
    #expect(tracker.stopAndSnapshot().isEmpty)

    // 跑步模式过滤 hAcc > 30 与过旧时间戳，并在暂停恢复后扣除暂停时长。
    tracker.start(activityKind: .running, startDate: t0) { _, _, _, _ in }
    tracker.ingestLocations([
        // 过旧点（早于 startDate - 5s）-> 拒绝
        CLLocation(
            coordinate: CLLocationCoordinate2D(latitude: 37.7740, longitude: -122.4194),
            altitude: 10,
            horizontalAccuracy: 5,
            verticalAccuracy: 5,
            timestamp: t0.addingTimeInterval(-10)
        ),
        // 低精度点（hAcc = 45 > 30）-> 拒绝
        CLLocation(
            coordinate: CLLocationCoordinate2D(latitude: 37.7748, longitude: -122.4194),
            altitude: 10,
            horizontalAccuracy: 45,
            verticalAccuracy: 5,
            timestamp: t0.addingTimeInterval(1)
        ),
        // 有效点 1（elapsed = 5 s）
        CLLocation(
            coordinate: CLLocationCoordinate2D(latitude: 37.7749, longitude: -122.4194),
            altitude: 10,
            horizontalAccuracy: 6,
            verticalAccuracy: 5,
            timestamp: t0.addingTimeInterval(5)
        ),
    ])

    trackerClock.advance(seconds: 10) // t0 + 10s 暂停
    tracker.pause()
    // 暂停期间的新点必须忽略。
    tracker.ingestLocations([
        CLLocation(
            coordinate: CLLocationCoordinate2D(latitude: 37.7755, longitude: -122.4194),
            altitude: 10,
            horizontalAccuracy: 5,
            verticalAccuracy: 5,
            timestamp: t0.addingTimeInterval(20)
        )
    ])

    trackerClock.advance(seconds: 30) // 暂停 30 秒，t0 + 40s 恢复
    tracker.resume()
    tracker.ingestLocations([
        // 恢复后有效点（t0 + 45s，扣除 30s 暂停 -> elapsed = 15s）
        CLLocation(
            coordinate: CLLocationCoordinate2D(latitude: 37.7752, longitude: -122.4194),
            altitude: 10,
            horizontalAccuracy: 5,
            verticalAccuracy: 5,
            timestamp: t0.addingTimeInterval(45)
        )
    ])

    let (snapshotPoints, snapshotLocations) = tracker.stopAndSnapshotLocations()
    #expect(snapshotPoints.count == 2)
    #expect(snapshotLocations.count == 2)
    #expect(abs(snapshotPoints[0].elapsedSeconds - 5.0) < 0.01)
    #expect(abs(snapshotPoints[1].elapsedSeconds - 15.0) < 0.01)

    // 3. 验证旧版不含 activityKind 字段的 receipt.json 仍向后兼容解码为 .strength。
    let legacyReceiptJSON = Data(#"""
    {
      "endingIntent": false,
      "minWriterSchema": 1,
      "storeSchema": 1,
      "syncLedger": {
        "processedEventDigests": {},
        "requiresUpgrade": false,
        "sets": {}
      }
    }
    """#.utf8)
    let decodedLegacy = try JSONDecoder().decode(WorkoutReceipt.self, from: legacyReceiptJSON)
    #expect(decodedLegacy.activityKind == .strength)
}
