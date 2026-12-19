import CoreLocation
import Foundation
import HealthKit
import TrainingCore

extension WorkoutPhase {
    var phaseRaw: String {
        switch self {
        case .idle: return "idle"
        case .requestingAccess: return "requestingAccess"
        case .running: return "running"
        case .paused: return "paused"
        case .ending: return "ending"
        case .saved: return "saved"
        case .interrupted: return "interrupted"
        case .failed: return "failed"
        }
    }
}

/// 可跨并发域传递的训练会话配置值类型（避免直接跨隔离域传递非 `Sendable` 的 `HKWorkoutConfiguration`）。
struct WorkoutLaunchConfig: Sendable, Equatable {
    let activityRawValue: UInt
    let locationRawValue: Int

    static let indoorStrength = WorkoutLaunchConfig(
        activityRawValue: HKWorkoutActivityType.traditionalStrengthTraining.rawValue,
        locationRawValue: HKWorkoutSessionLocationType.indoor.rawValue
    )

    static func forActivity(_ kind: WorkoutActivityKind) -> WorkoutLaunchConfig {
        switch kind {
        case .strength:
            return WorkoutLaunchConfig(
                activityRawValue: HKWorkoutActivityType.traditionalStrengthTraining.rawValue,
                locationRawValue: HKWorkoutSessionLocationType.indoor.rawValue
            )
        case .walking:
            return WorkoutLaunchConfig(
                activityRawValue: HKWorkoutActivityType.walking.rawValue,
                locationRawValue: HKWorkoutSessionLocationType.outdoor.rawValue
            )
        case .running:
            return WorkoutLaunchConfig(
                activityRawValue: HKWorkoutActivityType.running.rawValue,
                locationRawValue: HKWorkoutSessionLocationType.outdoor.rawValue
            )
        }
    }

    var inferredActivityKind: WorkoutActivityKind {
        switch HKWorkoutActivityType(rawValue: activityRawValue) {
        case .walking:
            return .walking
        case .running:
            return .running
        default:
            return .strength
        }
    }

    init(activityRawValue: UInt, locationRawValue: Int) {
        self.activityRawValue = activityRawValue
        self.locationRawValue = locationRawValue
    }

    init(_ configuration: HKWorkoutConfiguration) {
        self.activityRawValue = configuration.activityType.rawValue
        self.locationRawValue = configuration.locationType.rawValue
    }

    func makeHKConfiguration() -> HKWorkoutConfiguration {
        let config = HKWorkoutConfiguration()
        config.activityType = HKWorkoutActivityType(rawValue: activityRawValue) ?? .traditionalStrengthTraining
        config.locationType = HKWorkoutSessionLocationType(rawValue: locationRawValue) ?? .indoor
        return config
    }
}

enum WatchWorkoutAuthStatus: Sendable, Equatable {
    case authorized
    case denied
    case unavailable
}

enum WatchWorkoutDriverState: Sendable, Equatable {
    case running
    case paused
    case ended
    case stopped
}

enum WatchWorkoutDriverEvent: Sendable, Equatable {
    case stateChanged(WatchWorkoutDriverState)
    case metricsUpdated(heartRateBPM: Double?, activeKcal: Double?)
    case failed(String)
}

enum WatchWorkoutRecoveryResult: Sendable, Equatable {
    case none
    case activeSessionRecovered(startDate: Date?, elapsedSeconds: TimeInterval?, isPaused: Bool)
    case verifiedSaved(hkWorkoutUUID: UUID)
    case unverified
}

/// 可注入的 HealthKit 训练会话驱动协议，便于确定性单测覆盖授权拒绝、部分读数缺失、抢占中断、保存失败与恢复。
protocol WatchWorkoutDriver: Sendable {
    func setEventHandler(_ handler: @escaping @Sendable (WatchWorkoutDriverEvent) -> Void)
    func requestStrengthAuthorization() async -> WatchWorkoutAuthStatus
    func startStrengthSession(configuration: WorkoutLaunchConfig, startDate: Date) async throws(TrainingFailure)
    func pauseSession() async
    func resumeSession() async
    func finishAndSaveSession(endDate: Date) async throws(TrainingFailure) -> UUID
    func finishAndSaveSession(endDate: Date, routeLocations: [CLLocation]) async throws(TrainingFailure) -> UUID
    func recoverActiveSession() async -> WatchWorkoutRecoveryResult
    func verifyWorkoutExists(uuid: UUID) async -> Bool
}

extension WatchWorkoutDriver {
    func finishAndSaveSession(endDate: Date, routeLocations: [CLLocation]) async throws(TrainingFailure) -> UUID {
        try await finishAndSaveSession(endDate: endDate)
    }
}

/// 基于 `HKHealthStore`、`HKWorkoutSession` 与 `HKLiveWorkoutBuilder` 的真实系统力量训练驱动。
final class HealthKitSessionDriver: NSObject, HKWorkoutSessionDelegate, HKLiveWorkoutBuilderDelegate, WatchWorkoutDriver, @unchecked Sendable {
    private static let endWaitTimeoutSeconds: TimeInterval = 5.0

    private let healthStore: HKHealthStore
    private let lock = NSLock()

    private var eventHandler: (@Sendable (WatchWorkoutDriverEvent) -> Void)?
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?
    private var isExpectedFinish = false
    private var endWaitFinished = false
    private var endContinuation: CheckedContinuation<Void, Never>?
    private var latestHeartRateBPM: Double?
    private var latestActiveKcal: Double?

    init(healthStore: HKHealthStore = HKHealthStore()) {
        self.healthStore = healthStore
        super.init()
    }

    func setEventHandler(_ handler: @escaping @Sendable (WatchWorkoutDriverEvent) -> Void) {
        lock.lock()
        eventHandler = handler
        lock.unlock()
    }

    func requestStrengthAuthorization() async -> WatchWorkoutAuthStatus {
        guard HKHealthStore.isHealthDataAvailable() else {
            return .unavailable
        }
        let shareTypes: Set<HKSampleType> = [
            HKObjectType.workoutType(),
            HKSeriesType.workoutRoute(),
        ]
        let readTypes: Set<HKObjectType> = [
            HKObjectType.workoutType(),
            HKQuantityType(.heartRate),
            HKQuantityType(.activeEnergyBurned),
            HKQuantityType(.distanceWalkingRunning),
        ]
        do {
            try await healthStore.requestAuthorization(toShare: shareTypes, read: readTypes)
        } catch {
            return .denied
        }

        let writeStatus = healthStore.authorizationStatus(for: HKObjectType.workoutType())
        return writeStatus == .sharingAuthorized ? .authorized : .denied
    }

    func startStrengthSession(
        configuration: WorkoutLaunchConfig,
        startDate: Date
    ) async throws(TrainingFailure) {
        guard HKHealthStore.isHealthDataAvailable() else {
            throw .unavailable
        }
        let hkConfig = configuration.makeHKConfiguration()
        let newSession: HKWorkoutSession
        do {
            newSession = try HKWorkoutSession(healthStore: healthStore, configuration: hkConfig)
        } catch {
            throw .unavailable
        }

        let newBuilder = newSession.associatedWorkoutBuilder()
        let dataSource = HKLiveWorkoutDataSource(healthStore: healthStore, workoutConfiguration: hkConfig)
        dataSource.enableCollection(for: HKQuantityType(.heartRate), predicate: nil)
        dataSource.enableCollection(for: HKQuantityType(.activeEnergyBurned), predicate: nil)
        if configuration.inferredActivityKind.isCardio {
            dataSource.enableCollection(for: HKQuantityType(.distanceWalkingRunning), predicate: nil)
        }
        newBuilder.dataSource = dataSource

        newSession.delegate = self
        newBuilder.delegate = self

        lock.withLock {
            session = newSession
            builder = newBuilder
            isExpectedFinish = false
            endWaitFinished = false
            latestHeartRateBPM = nil
            latestActiveKcal = nil
        }

        newSession.startActivity(with: startDate)
        do {
            try await newBuilder.beginCollection(at: startDate)
        } catch {
            newSession.end()
            clearSessionReferences()
            throw .unavailable
        }
    }

    func pauseSession() async {
        let currentSession = lock.withLock { session }
        currentSession?.pause()
    }

    func resumeSession() async {
        let currentSession = lock.withLock { session }
        currentSession?.resume()
    }

    func finishAndSaveSession(endDate: Date) async throws(TrainingFailure) -> UUID {
        try await finishAndSaveSession(endDate: endDate, routeLocations: [])
    }

    func finishAndSaveSession(
        endDate: Date,
        routeLocations: [CLLocation]
    ) async throws(TrainingFailure) -> UUID {
        let (currentSession, currentBuilder) = lock.withLock { () -> (HKWorkoutSession?, HKLiveWorkoutBuilder?) in
            isExpectedFinish = true
            return (session, builder)
        }

        guard let currentSession, let currentBuilder else {
            throw .saveFailed
        }

        if currentSession.state != .ended && currentSession.state != .stopped {
            await waitForSessionToEnd(currentSession)
        }

        do {
            try await currentBuilder.endCollection(at: endDate)
            guard let savedWorkout = try await currentBuilder.finishWorkout() else {
                clearSessionReferences()
                throw TrainingFailure.saveFailed
            }
            if !routeLocations.isEmpty {
                await attachRouteLocations(routeLocations, to: savedWorkout)
            }
            let savedUUID = savedWorkout.uuid
            clearSessionReferences()
            return savedUUID
        } catch let failure as TrainingFailure {
            clearSessionReferences()
            throw failure
        } catch {
            clearSessionReferences()
            throw .saveFailed
        }
    }

    /// 尝试为已保存的有氧 `HKWorkout` 附加 GPS 路线；附加失败时静默降级，绝不影响主训练保存结果。
    func attachRouteLocations(_ locations: [CLLocation], to workout: HKWorkout) async {
        let validLocations = locations
            .filter {
                $0.horizontalAccuracy.isFinite
                    && $0.horizontalAccuracy > 0
                    && $0.horizontalAccuracy <= RouteTrackAnalyzer.maxHorizontalAccuracyMeters
            }
            .sorted { $0.timestamp < $1.timestamp }
        guard !validLocations.isEmpty else { return }

        let routeBuilder = HKWorkoutRouteBuilder(healthStore: healthStore, device: nil)
        do {
            try await routeBuilder.insertRouteData(validLocations)
            _ = try await routeBuilder.finishRoute(with: workout, metadata: nil)
        } catch {
            // 附加路线失败绝不撤销或阻断主 HKWorkout 保存。
        }
    }

    func recoverActiveSession() async -> WatchWorkoutRecoveryResult {
        guard HKHealthStore.isHealthDataAvailable() else {
            return .none
        }
        guard let recovered = try? await healthStore.recoverActiveWorkoutSession() else {
            return .none
        }

        let recoveredBuilder = recovered.associatedWorkoutBuilder()
        if recoveredBuilder.dataSource == nil {
            let config = recovered.workoutConfiguration
            let dataSource = HKLiveWorkoutDataSource(healthStore: healthStore, workoutConfiguration: config)
            dataSource.enableCollection(for: HKQuantityType(.heartRate), predicate: nil)
            dataSource.enableCollection(for: HKQuantityType(.activeEnergyBurned), predicate: nil)
            if config.activityType == .walking || config.activityType == .running {
                dataSource.enableCollection(for: HKQuantityType(.distanceWalkingRunning), predicate: nil)
            }
            recoveredBuilder.dataSource = dataSource
        }

        recovered.delegate = self
        recoveredBuilder.delegate = self

        let initialHR = extractHeartRate(from: recoveredBuilder)
        let initialKcal = extractActiveKcal(from: recoveredBuilder)

        lock.withLock {
            session = recovered
            builder = recoveredBuilder
            isExpectedFinish = false
            endWaitFinished = false
            latestHeartRateBPM = initialHR
            latestActiveKcal = initialKcal
        }

        if initialHR != nil || initialKcal != nil {
            emit(.metricsUpdated(heartRateBPM: initialHR, activeKcal: initialKcal))
        }
        let rawElapsed = recoveredBuilder.elapsedTime(at: Date())
        let elapsedSeconds: TimeInterval? = (rawElapsed.isFinite && rawElapsed >= 0) ? rawElapsed : nil
        return .activeSessionRecovered(
            startDate: recovered.startDate,
            elapsedSeconds: elapsedSeconds,
            isPaused: recovered.state == .paused
        )
    }

    func verifyWorkoutExists(uuid: UUID) async -> Bool {
        guard HKHealthStore.isHealthDataAvailable() else {
            return false
        }
        let predicate = HKQuery.predicateForObject(with: uuid)
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.workout(predicate)],
            sortDescriptors: [],
            limit: 1
        )
        do {
            let results = try await descriptor.result(for: healthStore)
            return results.contains(where: { $0.uuid == uuid })
        } catch {
            return false
        }
    }

    // MARK: - HKWorkoutSessionDelegate

    func workoutSession(
        _ workoutSession: HKWorkoutSession,
        didChangeTo toState: HKWorkoutSessionState,
        from fromState: HKWorkoutSessionState,
        date: Date
    ) {
        switch toState {
        case .running:
            emit(.stateChanged(.running))
        case .paused:
            emit(.stateChanged(.paused))
        case .ended, .stopped:
            let (expected, continuation) = lock.withLock { () -> (Bool, CheckedContinuation<Void, Never>?) in
                endWaitFinished = true
                let exp = isExpectedFinish
                let cont = endContinuation
                endContinuation = nil
                return (exp, cont)
            }
            continuation?.resume()
            if !expected {
                emit(.stateChanged(toState == .ended ? .ended : .stopped))
            }
        case .notStarted, .prepared:
            break
        @unknown default:
            break
        }
    }

    func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: any Error) {
        resumeEndWait()
        emit(.failed(error.localizedDescription))
    }

    // MARK: - HKLiveWorkoutBuilderDelegate

    func workoutBuilder(
        _ workoutBuilder: HKLiveWorkoutBuilder,
        didCollectDataOf collectedTypes: Set<HKSampleType>
    ) {
        var hrUpdated = false
        var kcalUpdated = false
        var newHR: Double?
        var newKcal: Double?

        if collectedTypes.contains(HKQuantityType(.heartRate)) {
            if let bpm = extractHeartRate(from: workoutBuilder) {
                newHR = bpm
                hrUpdated = true
            }
        }
        if collectedTypes.contains(HKQuantityType(.activeEnergyBurned)) {
            if let kcal = extractActiveKcal(from: workoutBuilder) {
                newKcal = kcal
                kcalUpdated = true
            }
        }
        guard hrUpdated || kcalUpdated else { return }

        lock.lock()
        if hrUpdated {
            latestHeartRateBPM = newHR
        }
        if kcalUpdated {
            latestActiveKcal = newKcal
        }
        let hrSnapshot = latestHeartRateBPM
        let kcalSnapshot = latestActiveKcal
        lock.unlock()

        emit(.metricsUpdated(heartRateBPM: hrSnapshot, activeKcal: kcalSnapshot))
    }

    func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {
        // 力量训练不依赖系统自动分段事件。
    }

    // MARK: - Private

    private func waitForSessionToEnd(_ currentSession: HKWorkoutSession) async {
        lock.withLock {
            endWaitFinished = false
            endContinuation = nil
        }
        await withTaskGroup(of: Void.self) { group in
            group.addTask {
                await withTaskCancellationHandler {
                    await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                        let shouldResumeImmediately = self.lock.withLock { () -> Bool in
                            if self.endWaitFinished
                                || currentSession.state == .ended
                                || currentSession.state == .stopped {
                                self.endWaitFinished = true
                                return true
                            }
                            self.endContinuation = continuation
                            return false
                        }
                        if shouldResumeImmediately {
                            continuation.resume()
                        } else {
                            currentSession.end()
                        }
                    }
                } onCancel: {
                    self.resumeEndWait()
                }
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(Self.endWaitTimeoutSeconds))
                self.resumeEndWait()
            }
            _ = await group.next()
            group.cancelAll()
        }
    }

    private func resumeEndWait() {
        let pending = lock.withLock { () -> CheckedContinuation<Void, Never>? in
            endWaitFinished = true
            let cont = endContinuation
            endContinuation = nil
            return cont
        }
        pending?.resume()
    }

    private func clearSessionReferences() {
        let pending = lock.withLock { () -> CheckedContinuation<Void, Never>? in
            session = nil
            builder = nil
            isExpectedFinish = false
            endWaitFinished = true
            let cont = endContinuation
            endContinuation = nil
            return cont
        }
        pending?.resume()
    }

    private func extractHeartRate(from workoutBuilder: HKLiveWorkoutBuilder) -> Double? {
        guard let stats = workoutBuilder.statistics(for: HKQuantityType(.heartRate)),
              let quantity = stats.mostRecentQuantity() else {
            return nil
        }
        let bpm = quantity.doubleValue(for: HKUnit.count().unitDivided(by: .minute()))
        return (bpm.isFinite && bpm > 0) ? bpm : nil
    }

    private func extractActiveKcal(from workoutBuilder: HKLiveWorkoutBuilder) -> Double? {
        guard let stats = workoutBuilder.statistics(for: HKQuantityType(.activeEnergyBurned)),
              let quantity = stats.sumQuantity() else {
            return nil
        }
        let kcal = quantity.doubleValue(for: .kilocalorie())
        return (kcal.isFinite && kcal >= 0) ? kcal : nil
    }

    private func emit(_ event: WatchWorkoutDriverEvent) {
        lock.lock()
        let handler = eventHandler
        lock.unlock()
        handler?(event)
    }
}

/// Apple Watch 力量训练真实适配器（WB）：
/// - 延迟授权（启动零弹窗，D01）。
/// - 管理 `HKWorkoutSession` + `HKLiveWorkoutBuilder`、50 Hz `WristMotionSampling`、原子 `receipt.json` 与双平面 `WatchConnectivityAdapter`。
/// - 严格禁止在心率采集期间调用任何 `WKInterfaceDevice.play(_:)` 触感接口（F07）。
/// - 取消 UI 订阅不会结束训练会话；串行化 `finishAndSave()` 确保单次保存。
actor HealthKitWorkoutAdapter: WatchStrengthControlling, WatchConnectivityEventHandling {
    static let live: HealthKitWorkoutAdapter = HealthKitWorkoutAdapter.makeLive()

    static func makeLive() -> HealthKitWorkoutAdapter {
        HealthKitWorkoutAdapter(
            driver: HealthKitSessionDriver(),
            sampler: CoreMotionWristSampler(),
            receiptStore: WorkoutReceiptStore(),
            connectivity: .shared,
            routeTracker: CoreLocationRouteTracker()
        )
    }

    static let deniedHealthMessage = "未获 Apple 健康写入权限，可在 iPhone 手记一组"
    static let unverifiedRecoveryMessage = "上次训练状态待核对，请先检查 Apple 健康"
    static let damagedStoreMessage = "本机收据文件异常，已保留原件"
    static let saveFailedMessage = "保存 Apple 健康失败，请核对记录"
    static let interruptedMessage = "训练已中断，请核对 Apple 健康"
    static let linkConfirmationFailedMessage = "手机未确认关联，请重试"
    static let linkPersistFailedMessage = "本地收据写入失败，请稍后重试关联"

    private static let maxExportMotionSamples = 1_500

    private enum SensorQueueItem: Sendable {
        case telemetryPacket(WristTelemetryPacket)
        case telemetrySummary(WristTelemetrySummary)
        case cardioUpdate(
            points: [RouteTrackPoint],
            stepCount: Int?,
            cadenceStepsPerMinute: Double?,
            isLocationAvailable: Bool
        )
        case barrier(CheckedContinuation<Void, Never>)
    }

    private let driver: any WatchWorkoutDriver
    private let sampler: any WristMotionSampling
    private let receiptStore: WorkoutReceiptStore
    private let connectivity: WatchConnectivityAdapter
    private let routeTracker: any CardioRouteTracking
    private let now: @Sendable () -> Date
    private let nowInstant: @Sendable () -> ContinuousClock.Instant

    private var didBind = false
    private var phase: WorkoutPhase = .idle
    private var sessionID: UUID?
    private var startedAtUTC: Date?
    private var activeRunStart: ContinuousClock.Instant?
    private var accumulatedActiveDuration: Duration = .zero
    private var heartRateBPM: Double?
    private var activeKcal: Double?

    private var activityKind: WorkoutActivityKind = .strength
    private var selectedExerciseID: String = SupportedWatchCandidateExercise.dumbbell_bicep_curl.rawValue
    private var candidateDetector: WristCandidateDetector?
    private var repCandidate: WatchRepCandidateSummary?
    private var lastCandidateSampleMs: Int64?
    private var sampleTimebaseOffsetMs: Int64 = 0
    private var recentMotionSamples: [WristMotionSample] = []

    private var cardioPoints: [RouteTrackPoint] = []
    private var cardioStepCount: Int?
    private var cardioCadenceSPM: Double?
    private var isCardioLocationAvailable = false
    private var cardioRouteTrackerStarted = false
    private var cardioMetrics: CardioMetrics?

    private var receipt: WorkoutReceipt = .empty
    private var receiptLockHeld = false
    private var receiptLockWaiters: [CheckedContinuation<Void, Never>] = []
    private var recoveryTask: Task<Void, Never>?
    private var linkState: WatchLinkState = .unlinked
    private var clockOffsetMs: Int64 = 0
    private var wearSide: WearWristSide = .unknown
    private var telemetrySummary: WristTelemetrySummary = .unavailable
    private var isRecoveringReceipt = false
    private var healthSaveMessage: String?
    private var isFinishing = false

    private var snapshotObservers: [UUID: AsyncStream<WorkoutSnapshot>.Continuation] = [:]
    private var extrasObservers: [UUID: AsyncStream<WatchWorkoutExtras>.Continuation] = [:]
    private var ticker: Task<Void, Never>?

    private let sensorContinuation: AsyncStream<SensorQueueItem>.Continuation
    private var pendingSensorStream: AsyncStream<SensorQueueItem>?
    private var sensorPumpTask: Task<Void, Never>?

    init(
        driver: any WatchWorkoutDriver,
        sampler: any WristMotionSampling,
        receiptStore: WorkoutReceiptStore,
        connectivity: WatchConnectivityAdapter,
        routeTracker: any CardioRouteTracking = CoreLocationRouteTracker(),
        now: @escaping @Sendable () -> Date = Date.init,
        nowInstant: @escaping @Sendable () -> ContinuousClock.Instant = { ContinuousClock.now }
    ) {
        self.driver = driver
        self.sampler = sampler
        self.receiptStore = receiptStore
        self.connectivity = connectivity
        self.routeTracker = routeTracker
        self.now = now
        self.nowInstant = nowInstant
        let (stream, continuation) = AsyncStream<SensorQueueItem>.makeStream(bufferingPolicy: .unbounded)
        self.sensorContinuation = continuation
        self.pendingSensorStream = stream
    }

    deinit {
        ticker?.cancel()
        recoveryTask?.cancel()
        sensorContinuation.finish()
        sensorPumpTask?.cancel()
    }

    // MARK: - Streams (Multi-Observer, Immediate Current Yield, Cancel Does Not End Workout)

    func snapshots() async -> AsyncStream<WorkoutSnapshot> {
        await ensureBound()
        let key = UUID()
        let (stream, continuation) = AsyncStream<WorkoutSnapshot>.makeStream(bufferingPolicy: .bufferingNewest(1))
        snapshotObservers[key] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeSnapshotObserver(key) }
        }
        continuation.yield(makeWorkoutSnapshot())
        refreshTicker()
        return stream
    }

    func extrasSnapshots() async -> AsyncStream<WatchWorkoutExtras> {
        await ensureBound()
        let key = UUID()
        let (stream, continuation) = AsyncStream<WatchWorkoutExtras>.makeStream(bufferingPolicy: .bufferingNewest(1))
        extrasObservers[key] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeExtrasObserver(key) }
        }
        continuation.yield(makeExtrasSnapshot())
        return stream
    }

    // MARK: - WatchTraining & Remote Cold Launch

    func startStrength() async {
        await startWorkout(kind: .strength, exerciseID: nil)
    }

    func startWorkout(kind: WorkoutActivityKind, exerciseID: String?) async {
        await startWorkout(
            configuration: WorkoutLaunchConfig.forActivity(kind),
            exerciseID: exerciseID
        )
    }

    /// 供手机端 `HKHealthStore.startWatchApp(with:)` 唤起手表力量或有氧训练时调用。
    func handleRemoteWorkoutConfiguration(_ configuration: HKWorkoutConfiguration) async {
        await handleRemoteWorkoutLaunch(WorkoutLaunchConfig(configuration))
    }

    /// 供 `WKApplicationDelegate` 传入 `Sendable` 启动配置，避免 Swift 6 跨并发域传递 `HKWorkoutConfiguration`。
    func handleRemoteWorkoutLaunch(_ launchConfig: WorkoutLaunchConfig) async {
        await ensureBound()
        await connectivity.activate()
        if phase == .idle {
            await recoverIfNeeded()
        }
        guard phase == .idle else { return }
        await startWorkout(configuration: launchConfig, exerciseID: nil)
    }

    private func startWorkout(configuration: WorkoutLaunchConfig, exerciseID: String?) async {
        if let activeRecovery = recoveryTask {
            await activeRecovery.value
        }
        await ensureBound()
        if let activeRecovery = recoveryTask {
            await activeRecovery.value
        }

        switch phase {
        case .running, .paused, .requestingAccess, .ending, .interrupted:
            return
        case .idle, .saved, .failed:
            break
        }

        // 先检查收据是否损坏或存在未核实训练意图，避免请求权限或覆盖收据文件。
        enum StartLoadOutcome {
            case loaded(WorkoutReceipt)
            case damaged
        }
        let loadOutcome: StartLoadOutcome = await withReceiptLock {
            do {
                return .loaded(try await self.receiptStore.load())
            } catch TrainingFailure.damagedStore {
                return .damaged
            } catch {
                return .loaded(.empty)
            }
        }

        switch phase {
        case .running, .paused, .requestingAccess, .ending, .interrupted:
            return
        case .idle, .saved, .failed:
            break
        }

        let loadedReceipt: WorkoutReceipt
        switch loadOutcome {
        case .damaged:
            phase = .failed(.damagedStore)
            healthSaveMessage = Self.damagedStoreMessage
            publishAll()
            await publishContextMirror(force: true)
            return
        case .loaded(let value):
            loadedReceipt = value
        }

        if loadedReceipt.activeSessionID != nil || loadedReceipt.endingIntent {
            receipt = loadedReceipt
            sessionID = loadedReceipt.activeSessionID
            startedAtUTC = loadedReceipt.startedAtUTC
            activityKind = loadedReceipt.activityKind
            if let linkedID = loadedReceipt.syncLedger.linkedSessionID {
                linkState = .linked(sessionID: linkedID, clockOffsetMs: 0)
            }
            phase = .interrupted
            healthSaveMessage = Self.unverifiedRecoveryMessage
            publishAll()
            await publishContextMirror(force: true)
            return
        }

        let targetKind = configuration.inferredActivityKind
        let trimmedExercise = exerciseID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let targetExerciseID = trimmedExercise.isEmpty
            ? SupportedWatchCandidateExercise.dumbbell_bicep_curl.rawValue
            : trimmedExercise

        activityKind = targetKind
        selectedExerciseID = targetExerciseID
        cardioMetrics = nil
        repCandidate = nil
        phase = .requestingAccess
        healthSaveMessage = nil
        publishAll()
        await publishContextMirror(force: true)

        let authStatus = await driver.requestStrengthAuthorization()
        guard phase == .requestingAccess else { return }
        switch authStatus {
        case .denied:
            phase = .failed(.denied)
            healthSaveMessage = Self.deniedHealthMessage
            publishAll()
            await publishContextMirror(force: true)
            return
        case .unavailable:
            phase = .failed(.unavailable)
            healthSaveMessage = targetKind.isCardio
                ? "当前设备不支持 Apple 健康有氧训练"
                : "当前设备不支持 Apple 健康力量训练"
            publishAll()
            await publishContextMirror(force: true)
            return
        case .authorized:
            break
        }

        let newSessionID = UUID()
        let startUTC = now()

        enum StartPersistOutcome {
            case saved(WorkoutReceipt)
            case damaged
            case warning(WorkoutReceipt, String)
        }
        let persistOutcome: StartPersistOutcome = await withReceiptLock {
            var nextReceipt = loadedReceipt
            nextReceipt.activeSessionID = newSessionID
            nextReceipt.startedAtUTC = startUTC
            nextReceipt.endingIntent = false
            nextReceipt.hkWorkoutUUID = nil
            nextReceipt.syncLedger = WatchSyncLedger()
            nextReceipt.requiresUpgrade = false
            nextReceipt.activityKind = targetKind
            do {
                try await self.receiptStore.save(nextReceipt)
                self.receipt = nextReceipt
                return .saved(nextReceipt)
            } catch TrainingFailure.damagedStore {
                return .damaged
            } catch {
                self.receipt = nextReceipt
                return .warning(nextReceipt, "本地收据写入失败，训练仍可保存至 Apple 健康")
            }
        }

        let nextReceipt: WorkoutReceipt
        let startupWarning: String?
        switch persistOutcome {
        case .damaged:
            phase = .failed(.damagedStore)
            healthSaveMessage = Self.damagedStoreMessage
            publishAll()
            await publishContextMirror(force: true)
            return
        case .saved(let saved):
            nextReceipt = saved
            startupWarning = nil
        case .warning(let unsaved, let warning):
            nextReceipt = unsaved
            startupWarning = warning
        }

        do {
            try await driver.startStrengthSession(configuration: configuration, startDate: startUTC)
        } catch {
            await withReceiptLock {
                if startupWarning == nil {
                    _ = try? await self.receiptStore.clearActiveSession(keepingLedger: false)
                }
                self.receipt = .empty
            }
            phase = .failed(error)
            healthSaveMessage = "无法启动 Apple 健康训练会话"
            publishAll()
            await publishContextMirror(force: true)
            return
        }

        receipt = nextReceipt
        sessionID = newSessionID
        startedAtUTC = startUTC
        activityKind = targetKind
        selectedExerciseID = targetExerciseID
        accumulatedActiveDuration = .zero
        activeRunStart = nowInstant()
        heartRateBPM = nil
        activeKcal = nil
        linkState = .unlinked
        clockOffsetMs = 0
        wearSide = sampler.wearSide
        telemetrySummary = .unavailable
        healthSaveMessage = startupWarning
        lastCandidateSampleMs = nil
        sampleTimebaseOffsetMs = 0
        recentMotionSamples.removeAll(keepingCapacity: false)
        cardioPoints = []
        cardioStepCount = nil
        cardioCadenceSPM = nil
        isCardioLocationAvailable = false
        cardioRouteTrackerStarted = false
        phase = .running

        if targetKind.isCardio {
            // 有氧步行/跑步：启动定位与计步追踪，不运行力量腕部候选检测。
            candidateDetector = nil
            repCandidate = nil
            cardioMetrics = .empty
            routeTracker.reset()
            startCardioRouteTracker(activityKind: targetKind, startDate: startUTC)
        } else {
            // 力量训练严格隔离：绝不启动 routeTracker，cardioMetrics 恒为 nil。
            cardioMetrics = nil
            candidateDetector = WristCandidateDetector(
                exerciseID: targetExerciseID,
                wearSide: wearSide
            )
            repCandidate = candidateDetector?.currentSummary
            sampler.resetSession()
            startMotionSampler(for: newSessionID)
        }

        refreshTicker()
        publishAll()
        await publishContextMirror(force: true)

        // 若手机当前可达，发起显式关联提议（绝不自动认领，等用户在手机确认后回发 confirmLink）。
        Task { [weak self] in
            await self?.proposeLinkToPhoneIfReachable(
                sessionID: newSessionID,
                activityKind: targetKind,
                startedAt: startUTC
            )
        }
    }

    func pause() async {
        guard phase == .running else { return }
        await drainSensorQueue()
        guard phase == .running else { return }
        freezeElapsedTime()
        if activityKind.isCardio {
            routeTracker.pause()
        } else {
            sampler.stop()
            let interruptMs = max(lastCandidateSampleMs ?? 0, currentElapsedMs())
            candidateDetector?.markSignalInterrupted(at: interruptMs)
            repCandidate = candidateDetector?.currentSummary
        }
        await driver.pauseSession()
        guard phase == .running else { return }
        phase = .paused
        if activityKind.isCardio {
            recomputeCardioMetrics()
        }
        refreshTicker()
        publishAll()
        await publishContextMirror(force: true)
    }

    func resume() async {
        guard phase == .paused, sessionID != nil else { return }
        await driver.resumeSession()
        guard phase == .paused, let currentSessionID = sessionID else { return }
        activeRunStart = nowInstant()
        phase = .running
        if activityKind.isCardio {
            if cardioRouteTrackerStarted {
                routeTracker.resume()
            } else {
                startCardioRouteTracker(activityKind: activityKind, startDate: startedAtUTC ?? now())
            }
            recomputeCardioMetrics()
        } else {
            let telemetrySessionID = receipt.syncLedger.linkedSessionID ?? currentSessionID
            startMotionSampler(for: telemetrySessionID)
        }
        refreshTicker()
        publishAll()
        await publishContextMirror(force: true)
    }

    func finishAndSave() async {
        guard !isFinishing else { return }
        switch phase {
        case .running, .paused:
            break
        case .idle, .requestingAccess, .ending, .saved, .interrupted, .failed:
            return
        }

        isFinishing = true
        defer { isFinishing = false }

        await drainSensorQueue()

        freezeElapsedTime()
        phase = .ending
        refreshTicker()

        var finalPacket: WristTelemetryPacket?
        var routeLocationsToAttach: [CLLocation] = []
        let effectiveSessionID = receipt.syncLedger.linkedSessionID ?? sessionID

        if activityKind.isCardio {
            let (recordedPoints, recordedLocations) = routeTracker.stopAndSnapshotLocations()
            cardioRouteTrackerStarted = false
            cardioPoints = recordedPoints
            routeLocationsToAttach = recordedLocations
            recomputeCardioMetrics()

            let encodablePoints = recordedPoints.filter(Self.isWireEncodableRoutePoint)
            if !encodablePoints.isEmpty,
               let targetSessionID = effectiveSessionID,
               let encodedRoute = try? RouteTrackCodec.encode(
                   sessionID: targetSessionID,
                   activityKind: activityKind,
                   points: encodablePoints
               ) {
                _ = await connectivity.stageAndTransferAuxiliaryFile(
                    data: encodedRoute,
                    fileExtension: "lwr1",
                    kind: ConnectivityKeys.routeFileKind,
                    sessionID: targetSessionID
                )
            }
        } else {
            // 同步刷出最后一包 50 Hz 遥测并馈入候选检测器，如有候选次数则经隔离通道 lymmSegment 上报后再停采（D05）。
            finalPacket = sampler.flushPendingBatch()
            if let tailSamples = finalPacket?.samples {
                for sample in tailSamples {
                    ingestStrengthSample(sample)
                }
            }
            if let targetSessionID = effectiveSessionID,
               let summary = candidateDetector?.currentSummary,
               summary.candidateReps > 0,
               let finalSegment = candidateDetector?.finalizeSegment(
                   sessionID: targetSessionID,
                   recordedAtUTC: now()
               ) {
                await connectivity.sendSegmentSummary(finalSegment)
            }
            sampler.stop()
        }

        // 在调用系统结束保存前先清理活动休息倒计时并持久化 endingIntent = true；若本地落盘失败不阻塞停止与保存。
        var receiptWarning: String? = await withReceiptLock {
            var candidate = self.receipt
            candidate.endingIntent = true
            candidate.syncLedger.clearRest()
            self.receipt = candidate
            do {
                try await self.receiptStore.save(candidate)
                return nil
            } catch {
                return "本地收据记录失败，已继续保存 Apple 健康训练"
            }
        }
        publishAll()

        // 严格顺序：先刷出最后一包遥测，再更新结束态 applicationContext 镜像。
        await connectivity.flushTelemetryAndMirrorBeforeEnd(
            finalPacket,
            endMirror: makeContextMirror()
        )

        do {
            let savedWorkoutUUID = try await driver.finishAndSaveSession(
                endDate: now(),
                routeLocations: routeLocationsToAttach
            )
            let postSaveWarning: String? = await withReceiptLock {
                var candidate = self.receipt
                candidate.endingIntent = false
                candidate.hkWorkoutUUID = savedWorkoutUUID
                candidate.activeSessionID = nil
                candidate.syncLedger.clearRest()
                self.receipt = candidate
                do {
                    try await self.receiptStore.save(candidate)
                    return nil
                } catch {
                    return "Apple 健康已保存，但本地收据更新失败"
                }
            }
            if receiptWarning == nil {
                receiptWarning = postSaveWarning
            }
            healthSaveMessage = receiptWarning
            phase = .saved
            publishAll()
            await publishContextMirror(force: true)
        } catch {
            // 保留 endingIntent == true 与 activeSessionID 供下次核对，绝不进入 .saved。
            healthSaveMessage = receiptWarning ?? Self.saveFailedMessage
            phase = .failed(.saveFailed)
            publishAll()
            await publishContextMirror(force: true)
        }
    }

    func resetCandidateForNextSet() async {
        await ensureBound()
        await drainSensorQueue()
        guard !activityKind.isCardio, candidateDetector != nil else { return }

        if let targetSessionID = receipt.syncLedger.linkedSessionID ?? sessionID,
           let summary = candidateDetector?.currentSummary,
           summary.candidateReps > 0,
           let segment = candidateDetector?.finalizeSegment(
               sessionID: targetSessionID,
               recordedAtUTC: now()
           ) {
            await connectivity.sendSegmentSummary(segment)
        }

        candidateDetector?.resetForNextSet()
        repCandidate = candidateDetector?.currentSummary
        lastCandidateSampleMs = nil
        publishExtras()
        await publishContextMirror(force: true)
    }

    func exportMTraceFile() async -> URL? {
        await ensureBound()
        await drainSensorQueue()
        guard !activityKind.isCardio,
              let targetSessionID = receipt.syncLedger.linkedSessionID ?? sessionID else {
            return nil
        }

        guard let jsonlData = try? MTraceExporter.encodeJSONL(
            sessionID: targetSessionID,
            exerciseID: selectedExerciseID,
            wearSide: wearSide,
            samples: recentMotionSamples,
            summary: repCandidate
        ) else {
            return nil
        }

        return await connectivity.stageAndTransferAuxiliaryFile(
            data: jsonlData,
            fileExtension: "mtrace.jsonl",
            kind: ConnectivityKeys.mtraceFileKind,
            sessionID: targetSessionID
        )
    }

    func diagnosticsSnapshot() async -> WatchDiagnosticsSnapshot {
        let conn = await connectivity.connectivityDiagnostics()
        let receiptInfo = await resolveReceiptStatus()
        let linkedID: UUID?
        if case .linked(let sessionID, _) = linkState {
            linkedID = sessionID
        } else {
            linkedID = receipt.syncLedger.linkedSessionID ?? receiptInfo.diskLinkedSessionID
        }
        let liveWearSide = (wearSide == .unknown) ? sampler.wearSide : wearSide
        return WatchDiagnosticsSnapshot(
            wcSupported: conn.supported,
            wcActivated: conn.activated,
            wcReachable: conn.reachable,
            linkedSessionID: linkedID,
            pendingAckCount: conn.pendingAcks,
            pendingSegmentCount: conn.pendingSegments,
            pendingFileCount: conn.pendingFiles,
            droppedTelemetryPackets: conn.droppedTelemetry,
            requestedTelemetryHz: telemetrySummary.requestedRateHz,
            actualTelemetryHz: telemetrySummary.actualRateHz,
            wearSide: liveWearSide,
            receiptStatus: receiptInfo.status,
            hapticsDisabledDuringHR: true
        )
    }

    private func resolveReceiptStatus() async -> (status: String, diskLinkedSessionID: UUID?) {
        if phase == .failed(.damagedStore) {
            return ("损坏（已保留原件）", nil)
        }

        enum DiskProbe {
            case loaded(WorkoutReceipt)
            case damaged
            case unavailable
        }
        let diskProbe: DiskProbe = await withReceiptLock {
            do {
                return .loaded(try await self.receiptStore.load())
            } catch TrainingFailure.damagedStore {
                return .damaged
            } catch {
                return .unavailable
            }
        }

        let effectiveReceipt: WorkoutReceipt
        let diskLinkedSessionID: UUID?
        switch diskProbe {
        case .damaged:
            return ("损坏（已保留原件）", nil)
        case .loaded(let persisted):
            diskLinkedSessionID = persisted.syncLedger.linkedSessionID
            if receipt.activeSessionID != nil || receipt.endingIntent || receipt.hkWorkoutUUID != nil {
                effectiveReceipt = receipt
            } else {
                effectiveReceipt = persisted
            }
        case .unavailable:
            diskLinkedSessionID = nil
            effectiveReceipt = receipt
        }

        if effectiveReceipt.endingIntent || phase == .interrupted {
            return ("存在未收尾收据", diskLinkedSessionID)
        }
        if effectiveReceipt.activeSessionID != nil {
            if phase == .running || phase == .paused {
                return ("进行中会话", diskLinkedSessionID)
            }
            return ("存在未收尾收据", diskLinkedSessionID)
        }
        if effectiveReceipt.hkWorkoutUUID != nil || phase == .saved {
            return ("已保存至 Apple 健康", diskLinkedSessionID)
        }
        return ("无活跃收据", diskLinkedSessionID)
    }

    // MARK: - WatchStrengthControlling (Explicit Link, Rest Controls, Recovery, Dismiss)

    func acceptLinkProposal(_ handshake: SessionHandshake) async {
        await ensureBound()
        guard handshake.protocolVersion == 1 else {
            await markRequiresUpgrade()
            return
        }

        let confirm = SessionHandshake(
            sessionID: handshake.sessionID,
            initiator: .watch,
            issuedAtUTC: now(),
            senderClockUnixMs: nowUnixMs()
        )
        let reply = await connectivity.sendControlMessage(.confirmLink(confirm))
        guard let reply, reply.ok else {
            if reply?.errorCode == "unsupportedVersion" {
                await markRequiresUpgrade()
            }
            if case .linked = linkState {
            } else {
                linkState = .pendingConfirmation(handshake)
            }
            healthSaveMessage = Self.linkConfirmationFailedMessage
            publishExtras()
            return
        }

        let offsetMs = handshake.estimatedClockOffsetMs(receiverUnixMs: nowUnixMs())
        enum AcceptPersistOutcome {
            case saved
            case damagedStore
            case writeFailed
        }
        let persistOutcome: AcceptPersistOutcome = await withReceiptLock {
            var candidate = self.receipt
            candidate.syncLedger.linkSession(handshake.sessionID)
            do {
                try await self.receiptStore.save(candidate)
                self.receipt = candidate
                return .saved
            } catch TrainingFailure.damagedStore {
                return .damagedStore
            } catch {
                return .writeFailed
            }
        }

        switch persistOutcome {
        case .damagedStore:
            phase = .failed(.damagedStore)
            healthSaveMessage = Self.damagedStoreMessage
            publishAll()
            await publishContextMirror(force: true)
            return
        case .writeFailed:
            if case .linked = linkState {
            } else {
                linkState = .pendingConfirmation(handshake)
            }
            healthSaveMessage = Self.linkPersistFailedMessage
            publishExtras()
            return
        case .saved:
            break
        }

        clockOffsetMs = offsetMs
        linkState = .linked(sessionID: handshake.sessionID, clockOffsetMs: offsetMs)
        if healthSaveMessage == Self.linkConfirmationFailedMessage
            || healthSaveMessage == Self.linkPersistFailedMessage {
            healthSaveMessage = nil
        }

        if phase == .running, !activityKind.isCardio {
            await restartStrengthMotionSampler(for: handshake.sessionID)
        }

        publishAll()
        await publishContextMirror(force: true)
    }

    func declineLinkProposal(_ handshake: SessionHandshake) async {
        if case .pendingConfirmation(let pending) = linkState,
           pending.sessionID == handshake.sessionID {
            linkState = .unlinked
            publishExtras()
            Task { [connectivity] in
                _ = await connectivity.sendControlMessage(.unlink(sessionID: handshake.sessionID))
            }
        }
    }

    func skipRest() async {
        await withReceiptLock {
            var candidate = self.receipt
            candidate.syncLedger.clearRest()
            self.receipt = candidate
            _ = try? await self.receiptStore.save(candidate)
        }
        publishAll()
        await publishContextMirror(force: true)
    }

    func extendRest(by seconds: TimeInterval) async {
        guard seconds > 0 else { return }
        await withReceiptLock {
            var candidate = self.receipt
            candidate.syncLedger.extendRest(by: seconds, now: self.now())
            self.receipt = candidate
            _ = try? await self.receiptStore.save(candidate)
        }
        publishAll()
        await publishContextMirror(force: true)
    }

    func dismissTerminalState() async {
        let previousPhase = phase
        switch previousPhase {
        case .saved, .interrupted, .failed:
            break
        case .idle, .requestingAccess, .running, .paused, .ending:
            return
        }

        sampler.stop()
        sampler.resetSession()
        if activityKind.isCardio {
            routeTracker.reset()
        }
        sessionID = nil
        startedAtUTC = nil
        activeRunStart = nil
        accumulatedActiveDuration = .zero
        heartRateBPM = nil
        activeKcal = nil
        linkState = .unlinked
        clockOffsetMs = 0
        telemetrySummary = .unavailable
        healthSaveMessage = nil
        activityKind = .strength
        selectedExerciseID = SupportedWatchCandidateExercise.dumbbell_bicep_curl.rawValue
        candidateDetector = nil
        repCandidate = nil
        lastCandidateSampleMs = nil
        sampleTimebaseOffsetMs = 0
        recentMotionSamples.removeAll(keepingCapacity: false)
        cardioPoints = []
        cardioStepCount = nil
        cardioCadenceSPM = nil
        isCardioLocationAvailable = false
        cardioRouteTrackerStarted = false
        cardioMetrics = nil
        phase = .idle

        // 若因收据损坏进入失败态，绝不覆盖或清空原损坏文件！
        if previousPhase != .failed(.damagedStore) {
            await withReceiptLock {
                self.receipt = .empty
                _ = try? await self.receiptStore.clearActiveSession(keepingLedger: false)
            }
        }

        refreshTicker()
        publishAll()
        await publishContextMirror(force: true)
    }

    func recoverIfNeeded() async {
        if let existing = recoveryTask {
            await existing.value
            return
        }
        guard phase == .idle else { return }

        let task = Task<Void, Never> { [weak self] in
            await self?.performRecovery()
        }
        recoveryTask = task
        await task.value
    }

    private func performRecovery() async {
        var publishedRecovering = false
        defer {
            recoveryTask = nil
            if publishedRecovering {
                isRecoveringReceipt = false
                publishExtras()
            }
        }

        await ensureBound()
        guard phase == .idle else { return }

        isRecoveringReceipt = true
        publishedRecovering = true
        publishExtras()

        enum RecoveryLoadOutcome {
            case loaded(WorkoutReceipt)
            case damaged
            case aborted
        }
        let loadOutcome: RecoveryLoadOutcome = await withReceiptLock {
            guard self.phase == .idle else { return .aborted }
            do {
                let value = try await self.receiptStore.load()
                guard self.phase == .idle else { return .aborted }
                self.receipt = value
                return .loaded(value)
            } catch TrainingFailure.damagedStore {
                return .damaged
            } catch {
                guard self.phase == .idle else { return .aborted }
                self.receipt = .empty
                return .loaded(.empty)
            }
        }
        guard phase == .idle else { return }

        let loaded: WorkoutReceipt
        switch loadOutcome {
        case .damaged:
            phase = .failed(.damagedStore)
            healthSaveMessage = Self.damagedStoreMessage
            publishAll()
            await publishContextMirror(force: true)
            return
        case .aborted:
            return
        case .loaded(let value):
            loaded = value
        }

        let recovery = await driver.recoverActiveSession()
        guard phase == .idle else { return }

        switch recovery {
        case .activeSessionRecovered(let hkStartDate, let elapsedSeconds, let isPaused):
            let restoredSessionID = loaded.activeSessionID ?? UUID()
            let restoredStart = hkStartDate ?? loaded.startedAtUTC ?? now()
            let restoredElapsed = elapsedSeconds.flatMap { ($0.isFinite && $0 >= 0) ? $0 : nil }
                ?? max(0, now().timeIntervalSince(restoredStart))
            if receipt.activeSessionID != restoredSessionID {
                await withReceiptLock {
                    guard self.phase == .idle else { return }
                    var candidate = self.receipt
                    candidate.activeSessionID = restoredSessionID
                    candidate.startedAtUTC = restoredStart
                    self.receipt = candidate
                    _ = try? await self.receiptStore.save(candidate)
                }
                guard phase == .idle else { return }
            }
            sessionID = restoredSessionID
            startedAtUTC = restoredStart
            activityKind = loaded.activityKind
            accumulatedActiveDuration = .seconds(restoredElapsed)
            wearSide = sampler.wearSide
            if let linkedID = receipt.syncLedger.linkedSessionID {
                linkState = .linked(sessionID: linkedID, clockOffsetMs: 0)
            } else {
                linkState = .unlinked
            }
            if activityKind.isCardio {
                candidateDetector = nil
                repCandidate = nil
                cardioPoints = []
                cardioStepCount = nil
                cardioCadenceSPM = nil
                isCardioLocationAvailable = false
                cardioMetrics = .empty
            } else {
                cardioMetrics = nil
                candidateDetector = WristCandidateDetector(
                    exerciseID: selectedExerciseID,
                    wearSide: wearSide
                )
                repCandidate = candidateDetector?.currentSummary
            }
            if isPaused {
                phase = .paused
                activeRunStart = nil
            } else {
                phase = .running
                activeRunStart = nowInstant()
                if activityKind.isCardio {
                    startCardioRouteTracker(activityKind: activityKind, startDate: restoredStart)
                } else {
                    let telemetrySessionID = receipt.syncLedger.linkedSessionID ?? restoredSessionID
                    startMotionSampler(for: telemetrySessionID)
                }
            }
            refreshTicker()
            publishAll()
            await publishContextMirror(force: true)
            return

        case .verifiedSaved(let hkUUID):
            await withReceiptLock {
                guard self.phase == .idle else { return }
                var candidate = self.receipt
                candidate.endingIntent = false
                candidate.hkWorkoutUUID = hkUUID
                candidate.activeSessionID = nil
                self.receipt = candidate
                _ = try? await self.receiptStore.save(candidate)
            }
            return

        case .none, .unverified:
            break
        }

        // 未能恢复运行中的系统会话：检查收据是否存在未确认的训练意图。
        if loaded.activeSessionID != nil || loaded.endingIntent {
            if let hkUUID = loaded.hkWorkoutUUID, await driver.verifyWorkoutExists(uuid: hkUUID) {
                guard phase == .idle else { return }
                await withReceiptLock {
                    guard self.phase == .idle else { return }
                    var candidate = self.receipt
                    candidate.activeSessionID = nil
                    candidate.endingIntent = false
                    self.receipt = candidate
                    _ = try? await self.receiptStore.save(candidate)
                }
                return
            }
            guard phase == .idle else { return }

            // 无法核实 Apple 健康记录：保持 .interrupted 并提示核对，严禁自动新建第二条训练（PRD02）。
            sessionID = loaded.activeSessionID
            startedAtUTC = loaded.startedAtUTC
            activityKind = loaded.activityKind
            if let linkedID = loaded.syncLedger.linkedSessionID {
                linkState = .linked(sessionID: linkedID, clockOffsetMs: 0)
            }
            phase = .interrupted
            healthSaveMessage = Self.unverifiedRecoveryMessage
            publishAll()
            await publishContextMirror(force: true)
        }
    }

    // MARK: - WatchConnectivityEventHandling

    func handleIncomingEventData(_ rawData: Data) async -> SyncEnvelope? {
        enum IncomingEventOutcome {
            case ack(SyncEnvelope)
            case requiresUpgrade
            case ignored
        }
        let outcome: IncomingEventOutcome = await withReceiptLock {
            var candidate = self.receipt
            let skewSeconds = Double(self.clockOffsetMs) / 1000.0
            let receiveOutcome = candidate.syncLedger.receive(
                rawData,
                now: self.now(),
                clockSkewSeconds: skewSeconds,
                currentElapsedMs: self.currentElapsedMs()
            )

            switch receiveOutcome {
            case .applied(let ack, _), .duplicate(let ack), .superseded(let ack):
                // 严格 persist-before-ack：先原子写入 receipt.json，成功后才更新内存并返回回执。
                do {
                    try await self.receiptStore.save(candidate)
                } catch {
                    return .ignored
                }
                self.receipt = candidate
                return .ack(ack)

            case .requiresUpgrade:
                // 保留已有本机记录，置位升级提示，绝不发成功回执。
                _ = try? await self.receiptStore.save(candidate)
                self.receipt.syncLedger = candidate.syncLedger
                return .requiresUpgrade

            case .sessionMismatch, .conflict:
                return .ignored
            }
        }

        switch outcome {
        case .ack(let ack):
            publishAll()
            await publishContextMirror(force: true)
            return ack
        case .requiresUpgrade:
            publishExtras()
            return nil
        case .ignored:
            return nil
        }
    }

    func handleControlCommand(_ command: WatchControlCommand) async -> WatchControlReply {
        switch command {
        case .status:
            return makeControlReply(ok: true, errorCode: nil)

        case .pause:
            guard phase == .running else {
                return makeControlReply(ok: phase == .paused, errorCode: phase == .paused ? nil : "invalidPhase")
            }
            await pause()
            return makeControlReply(ok: phase == .paused, errorCode: nil)

        case .resume:
            guard phase == .paused else {
                return makeControlReply(ok: phase == .running, errorCode: phase == .running ? nil : "invalidPhase")
            }
            await resume()
            return makeControlReply(ok: phase == .running, errorCode: nil)

        case .end:
            guard phase == .running || phase == .paused else {
                return makeControlReply(ok: false, errorCode: "invalidPhase")
            }
            await finishAndSave()
            return makeControlReply(ok: phase == .saved, errorCode: phase == .saved ? nil : "saveFailed")

        case .proposeLink(let handshake):
            guard handshake.protocolVersion == 1 else {
                await markRequiresUpgrade()
                return makeControlReply(ok: false, errorCode: "unsupportedVersion")
            }
            guard phase == .running || phase == .paused else {
                return makeControlReply(ok: false, errorCode: "notActive")
            }
            if let existingLinkedID = receipt.syncLedger.linkedSessionID {
                if existingLinkedID == handshake.sessionID {
                    return makeControlReply(ok: true, errorCode: nil)
                }
                return makeControlReply(ok: false, errorCode: "alreadyLinked")
            }
            if case .linked(let linkedID, _) = linkState {
                if linkedID == handshake.sessionID {
                    return makeControlReply(ok: true, errorCode: nil)
                }
                return makeControlReply(ok: false, errorCode: "alreadyLinked")
            }
            linkState = .pendingConfirmation(handshake)
            publishExtras()
            return makeControlReply(ok: true, errorCode: nil)

        case .confirmLink(let handshake):
            guard handshake.protocolVersion == 1 else {
                await markRequiresUpgrade()
                return makeControlReply(ok: false, errorCode: "unsupportedVersion")
            }
            guard phase == .running || phase == .paused else {
                return makeControlReply(ok: false, errorCode: "notActive")
            }

            let isAlreadyLinkedToSame = (receipt.syncLedger.linkedSessionID == handshake.sessionID)
            let isWatchInitiatedSession = (sessionID == handshake.sessionID)

            if !isAlreadyLinkedToSame {
                if case .pendingConfirmation(let pending) = linkState,
                   pending.sessionID == handshake.sessionID {
                    return makeControlReply(ok: false, errorCode: "confirmationRequired")
                }
                if let existingLinkedID = receipt.syncLedger.linkedSessionID,
                   existingLinkedID != handshake.sessionID {
                    return makeControlReply(ok: false, errorCode: "alreadyLinked")
                }
                guard isWatchInitiatedSession else {
                    return makeControlReply(ok: false, errorCode: "sessionMismatch")
                }
            }

            let offsetMs = handshake.estimatedClockOffsetMs(receiverUnixMs: nowUnixMs())
            enum ConfirmPersistOutcome {
                case saved(previousTelemetrySessionID: UUID?)
                case notActive
                case failed
            }
            let persistOutcome: ConfirmPersistOutcome = await withReceiptLock {
                guard self.phase == .running || self.phase == .paused else {
                    return .notActive
                }
                let previousTelemetryID = self.receipt.syncLedger.linkedSessionID ?? self.sessionID
                var candidate = self.receipt
                candidate.syncLedger.linkSession(handshake.sessionID)
                do {
                    try await self.receiptStore.save(candidate)
                } catch {
                    return .failed
                }
                self.receipt = candidate
                return .saved(previousTelemetrySessionID: previousTelemetryID)
            }

            switch persistOutcome {
            case .notActive:
                return makeControlReply(ok: false, errorCode: "notActive")
            case .failed:
                return makeControlReply(ok: false, errorCode: "persistFailed")
            case .saved(let previousTelemetrySessionID):
                clockOffsetMs = offsetMs
                linkState = .linked(sessionID: handshake.sessionID, clockOffsetMs: offsetMs)
                if phase == .running, !activityKind.isCardio, previousTelemetrySessionID != handshake.sessionID {
                    await restartStrengthMotionSampler(for: handshake.sessionID)
                }
                publishAll()
                await publishContextMirror(force: true)
                return makeControlReply(ok: true, errorCode: nil)
            }

        case .unlink(let targetSessionID):
            let (changed, unlinkedActiveSession): (Bool, Bool) = await withReceiptLock {
                var didChange = false
                var didUnlinkActive = false
                if self.receipt.syncLedger.linkedSessionID == targetSessionID {
                    var candidate = self.receipt
                    candidate.syncLedger.unlinkSession()
                    self.receipt = candidate
                    _ = try? await self.receiptStore.save(candidate)
                    self.linkState = .unlinked
                    self.clockOffsetMs = 0
                    didChange = true
                    didUnlinkActive = true
                } else if case .pendingConfirmation(let pending) = self.linkState,
                          pending.sessionID == targetSessionID {
                    self.linkState = .unlinked
                    didChange = true
                }
                return (didChange, didUnlinkActive)
            }
            if changed {
                if unlinkedActiveSession, phase == .running, !activityKind.isCardio, let currentSessionID = sessionID,
                   currentSessionID != targetSessionID {
                    await restartStrengthMotionSampler(for: currentSessionID)
                }
                publishAll()
                await publishContextMirror(force: true)
            }
            return makeControlReply(ok: true, errorCode: nil)

        case .skipRest(let targetSessionID):
            let matched = await withReceiptLock { () -> Bool in
                guard self.receipt.syncLedger.linkedSessionID == targetSessionID else {
                    return false
                }
                var candidate = self.receipt
                candidate.syncLedger.clearRest()
                self.receipt = candidate
                _ = try? await self.receiptStore.save(candidate)
                return true
            }
            guard matched else {
                return makeControlReply(ok: false, errorCode: "sessionMismatch")
            }
            publishAll()
            await publishContextMirror(force: true)
            return makeControlReply(ok: true, errorCode: nil)

        case .extendRest(let targetSessionID, let seconds):
            enum ExtendOutcome {
                case ok
                case sessionMismatch
                case invalidInput
            }
            let outcome: ExtendOutcome = await withReceiptLock {
                guard self.receipt.syncLedger.linkedSessionID == targetSessionID else {
                    return .sessionMismatch
                }
                guard seconds > 0 else {
                    return .invalidInput
                }
                var candidate = self.receipt
                candidate.syncLedger.extendRest(by: TimeInterval(seconds), now: self.now())
                self.receipt = candidate
                _ = try? await self.receiptStore.save(candidate)
                return .ok
            }
            switch outcome {
            case .sessionMismatch:
                return makeControlReply(ok: false, errorCode: "sessionMismatch")
            case .invalidInput:
                return makeControlReply(ok: false, errorCode: "invalidInput")
            case .ok:
                publishAll()
                await publishContextMirror(force: true)
                return makeControlReply(ok: true, errorCode: nil)
            }
        }
    }

    func handleReachabilityChanged(_ isReachable: Bool) async {
        if isReachable, phase == .running || phase == .paused {
            await publishContextMirror(force: true)
        }
    }

    // MARK: - Private Wiring & Event Handlers

    private func markRequiresUpgrade() async {
        await withReceiptLock {
            var candidate = self.receipt
            candidate.requiresUpgrade = true
            self.receipt = candidate
            _ = try? await self.receiptStore.save(candidate)
        }
        publishExtras()
    }

    private func withReceiptLock<T>(_ body: () async -> T) async -> T {
        while receiptLockHeld {
            await withCheckedContinuation { continuation in
                receiptLockWaiters.append(continuation)
            }
        }
        receiptLockHeld = true
        defer {
            receiptLockHeld = false
            if !receiptLockWaiters.isEmpty {
                let next = receiptLockWaiters.removeFirst()
                next.resume()
            }
        }
        return await body()
    }

    private func ensureBound() async {
        ensureSensorPumpStarted()
        guard !didBind else { return }
        didBind = true
        driver.setEventHandler { [weak self] event in
            Task { [weak self] in
                await self?.handleDriverEvent(event)
            }
        }
        await connectivity.bind(handler: self)
    }

    private func ensureSensorPumpStarted() {
        guard sensorPumpTask == nil, let stream = pendingSensorStream else { return }
        pendingSensorStream = nil
        sensorPumpTask = Task { [weak self] in
            for await item in stream {
                guard let self else { return }
                switch item {
                case .telemetryPacket(let packet):
                    await self.handleTelemetryPacket(packet)
                case .telemetrySummary(let summary):
                    await self.handleTelemetrySummary(summary)
                case .cardioUpdate(let points, let stepCount, let cadenceSPM, let isLocationAvailable):
                    await self.handleCardioRouteUpdate(
                        points: points,
                        stepCount: stepCount,
                        cadenceStepsPerMinute: cadenceSPM,
                        isLocationAvailable: isLocationAvailable
                    )
                case .barrier(let done):
                    done.resume()
                }
            }
        }
    }

    /// 供内部生命周期切换与测试等待所有已排队的传感器回调按 FIFO 处理完毕。
    func drainSensorQueue() async {
        ensureSensorPumpStarted()
        await withCheckedContinuation { continuation in
            sensorContinuation.yield(.barrier(continuation))
        }
    }

    private func handleDriverEvent(_ event: WatchWorkoutDriverEvent) async {
        switch event {
        case .metricsUpdated(let hr, let kcal):
            guard phase == .running || phase == .paused else { return }
            if let hr, hr.isFinite, hr > 0 {
                heartRateBPM = hr
            }
            if let kcal, kcal.isFinite, kcal >= 0 {
                activeKcal = kcal
            }
            publishSnapshot()
            await publishContextMirror(force: false)

        case .stateChanged(let state):
            switch state {
            case .paused:
                if phase == .running {
                    freezeElapsedTime()
                    if activityKind.isCardio {
                        routeTracker.pause()
                    } else {
                        sampler.stop()
                        let interruptMs = max(lastCandidateSampleMs ?? 0, currentElapsedMs())
                        candidateDetector?.markSignalInterrupted(at: interruptMs)
                        repCandidate = candidateDetector?.currentSummary
                    }
                    phase = .paused
                    if activityKind.isCardio {
                        recomputeCardioMetrics()
                    }
                    refreshTicker()
                    publishAll()
                    await publishContextMirror(force: true)
                }
            case .running:
                if phase == .paused, let currentSessionID = sessionID {
                    activeRunStart = nowInstant()
                    phase = .running
                    if activityKind.isCardio {
                        if cardioRouteTrackerStarted {
                            routeTracker.resume()
                        } else {
                            startCardioRouteTracker(activityKind: activityKind, startDate: startedAtUTC ?? now())
                        }
                        recomputeCardioMetrics()
                    } else {
                        let telemetrySessionID = receipt.syncLedger.linkedSessionID ?? currentSessionID
                        startMotionSampler(for: telemetrySessionID)
                    }
                    refreshTicker()
                    publishAll()
                    await publishContextMirror(force: true)
                }
            case .ended, .stopped:
                if !isFinishing, phase == .running || phase == .paused {
                    handleUnexpectedInterruption(message: Self.interruptedMessage)
                    await publishContextMirror(force: true)
                }
            }

        case .failed:
            if !isFinishing, phase == .running || phase == .paused {
                handleUnexpectedInterruption(message: Self.interruptedMessage)
                await publishContextMirror(force: true)
            }
        }
    }

    private func handleUnexpectedInterruption(message: String) {
        freezeElapsedTime()
        if activityKind.isCardio {
            let recordedPoints = routeTracker.stopAndSnapshot()
            cardioRouteTrackerStarted = false
            cardioPoints = recordedPoints
            recomputeCardioMetrics()
        } else {
            sampler.stop()
            let interruptMs = max(lastCandidateSampleMs ?? 0, currentElapsedMs())
            candidateDetector?.markSignalInterrupted(at: interruptMs)
            repCandidate = candidateDetector?.currentSummary
        }
        phase = .interrupted
        healthSaveMessage = message
        refreshTicker()
        publishAll()
    }

    private func startMotionSampler(for telemetrySessionID: UUID) {
        let continuation = sensorContinuation
        sampler.start(
            sessionID: telemetrySessionID,
            onPacket: { packet in
                continuation.yield(.telemetryPacket(packet))
            },
            onSummary: { summary in
                continuation.yield(.telemetrySummary(summary))
            }
        )
    }

    private func startCardioRouteTracker(activityKind: WorkoutActivityKind, startDate: Date) {
        guard activityKind.isCardio else { return }
        cardioRouteTrackerStarted = true
        let continuation = sensorContinuation
        routeTracker.start(
            activityKind: activityKind,
            startDate: startDate,
            onUpdate: { points, stepCount, cadenceSPM, isLocationAvailable in
                continuation.yield(
                    .cardioUpdate(
                        points: points,
                        stepCount: stepCount,
                        cadenceStepsPerMinute: cadenceSPM,
                        isLocationAvailable: isLocationAvailable
                    )
                )
            }
        )
    }

    private func handleTelemetryPacket(_ packet: WristTelemetryPacket) async {
        guard phase == .running else { return }
        if !activityKind.isCardio {
            let matchesSession = (packet.sessionID == sessionID)
                || (packet.sessionID == receipt.syncLedger.linkedSessionID)
            if matchesSession {
                let previousCandidate = repCandidate
                for sample in packet.samples {
                    ingestStrengthSample(sample)
                }
                if repCandidate != previousCandidate {
                    publishExtras()
                    await publishContextMirror(force: false)
                }
            }
        }
        let sent = await connectivity.sendTelemetryPacket(packet)
        if !sent {
            sampler.recordTransportDrop()
        }
    }

    private func restartStrengthMotionSampler(for telemetrySessionID: UUID) async {
        // 先停旧采样并排空入站传感器队列，避免旧会话排队包在偏移更新后毒化候选检测器单调时基。
        sampler.stop()
        await drainSensorQueue()
        guard phase == .running, !activityKind.isCardio else { return }
        if let lastMs = lastCandidateSampleMs {
            // 会话关联切换会重置底层采样器时钟原点；推进 200 ms 缺口避免新旧时钟倒退并确保不插值跨次。
            sampleTimebaseOffsetMs = lastMs + 200
        }
        sampler.resetSession()
        startMotionSampler(for: telemetrySessionID)
    }

    private func ingestStrengthSample(_ sample: WristMotionSample) {
        guard !activityKind.isCardio else { return }
        let adjustedSample: WristMotionSample
        if sampleTimebaseOffsetMs > 0 && sample.monotonicMs >= 0 {
            adjustedSample = WristMotionSample(
                monotonicMs: sample.monotonicMs + sampleTimebaseOffsetMs,
                qx: sample.qx,
                qy: sample.qy,
                qz: sample.qz,
                qw: sample.qw,
                rx: sample.rx,
                ry: sample.ry,
                rz: sample.rz,
                ax: sample.ax,
                ay: sample.ay,
                az: sample.az,
                gravityPackedX: sample.gravityPackedX,
                gravityPackedY: sample.gravityPackedY,
                gravityPackedZ: sample.gravityPackedZ
            )
        } else {
            adjustedSample = sample
        }
        recentMotionSamples.append(adjustedSample)
        if recentMotionSamples.count > Self.maxExportMotionSamples {
            recentMotionSamples.removeFirst(recentMotionSamples.count - Self.maxExportMotionSamples)
        }
        if adjustedSample.monotonicMs >= 0 {
            if let existing = lastCandidateSampleMs {
                lastCandidateSampleMs = max(existing, adjustedSample.monotonicMs)
            } else {
                lastCandidateSampleMs = adjustedSample.monotonicMs
            }
        }
        if candidateDetector != nil {
            repCandidate = candidateDetector?.ingest(adjustedSample)
        }
    }

    private func handleTelemetrySummary(_ summary: WristTelemetrySummary) {
        telemetrySummary = summary
        publishExtras()
    }

    private func handleCardioRouteUpdate(
        points: [RouteTrackPoint],
        stepCount: Int?,
        cadenceStepsPerMinute: Double?,
        isLocationAvailable: Bool
    ) async {
        guard activityKind.isCardio, phase == .running || phase == .paused else { return }
        cardioPoints = points
        cardioStepCount = stepCount
        cardioCadenceSPM = cadenceStepsPerMinute
        isCardioLocationAvailable = isLocationAvailable
        recomputeCardioMetrics()
        publishExtras()
        await publishContextMirror(force: false)
    }

    private func recomputeCardioMetrics() {
        guard activityKind.isCardio else {
            cardioMetrics = nil
            return
        }
        let clockSeconds = Double(currentElapsedMs()) / 1000.0
        let routeSpanSeconds = cardioPoints.last?.elapsedSeconds ?? 0.0
        let activeSeconds = max(clockSeconds, routeSpanSeconds)
        cardioMetrics = RouteTrackAnalyzer.computeMetrics(
            points: cardioPoints,
            activeElapsedSeconds: activeSeconds,
            isPaused: phase == .paused,
            stepCount: cardioStepCount,
            cadenceStepsPerMinute: cardioCadenceSPM,
            isLocationAvailable: isCardioLocationAvailable
        )
    }

    private static func isWireEncodableRoutePoint(_ point: RouteTrackPoint) -> Bool {
        point.latitude.isFinite && (-90.0...90.0).contains(point.latitude)
            && point.longitude.isFinite && (-180.0...180.0).contains(point.longitude)
            && point.elapsedSeconds.isFinite && point.elapsedSeconds >= 0 && Float(point.elapsedSeconds).isFinite
            && point.altitudeMeters.isFinite && Float(point.altitudeMeters).isFinite
            && point.horizontalAccuracyMeters.isFinite && Float(point.horizontalAccuracyMeters).isFinite
            && point.speedMetersPerSecond.isFinite && Float(point.speedMetersPerSecond).isFinite
    }

    private func proposeLinkToPhoneIfReachable(
        sessionID: UUID,
        activityKind: WorkoutActivityKind,
        startedAt: Date
    ) async {
        guard phase == .running,
              self.sessionID == sessionID,
              linkState == .unlinked,
              await connectivity.isReachable else {
            return
        }
        let handshake = SessionHandshake(
            sessionID: sessionID,
            initiator: .watch,
            activityType: activityKind.activityIdentifier,
            issuedAtUTC: startedAt,
            senderClockUnixMs: Int64(startedAt.timeIntervalSince1970 * 1000)
        )
        _ = await connectivity.sendControlMessage(.proposeLink(handshake))
    }

    // MARK: - Elapsed Time & Snapshot Builders

    private func freezeElapsedTime() {
        if let start = activeRunStart {
            let delta = start.duration(to: nowInstant())
            if delta > .zero {
                accumulatedActiveDuration += delta
            }
            activeRunStart = nil
        }
    }

    private func currentElapsedMs() -> Int64 {
        var total = accumulatedActiveDuration
        if let start = activeRunStart {
            let delta = start.duration(to: nowInstant())
            if delta > .zero {
                total += delta
            }
        }
        let components = total.components
        let ms = components.seconds * 1000 + components.attoseconds / 1_000_000_000_000_000
        return max(0, ms)
    }

    private func nowUnixMs() -> Int64 {
        Int64(now().timeIntervalSince1970 * 1000)
    }

    private func makeWorkoutSnapshot() -> WorkoutSnapshot {
        WorkoutSnapshot(
            sessionID: sessionID,
            phase: phase,
            elapsedMs: currentElapsedMs(),
            heartRateBPM: heartRateBPM,
            activeKcal: activeKcal,
            lastConfirmedReps: receipt.syncLedger.lastConfirmedReps,
            restUntil: receipt.syncLedger.activeRestUntilUTC
        )
    }

    private func makeExtrasSnapshot() -> WatchWorkoutExtras {
        WatchWorkoutExtras(
            linkState: linkState,
            wearSide: wearSide,
            telemetrySummary: telemetrySummary,
            lastConfirmedExerciseID: receipt.syncLedger.lastConfirmedExerciseID,
            requiresUpgrade: receipt.requiresUpgrade || receipt.syncLedger.requiresUpgrade,
            isRecoveringReceipt: isRecoveringReceipt,
            healthSaveMessage: healthSaveMessage,
            activityKind: activityKind,
            cardioMetrics: activityKind.isCardio ? cardioMetrics : nil,
            repCandidate: activityKind.isCardio ? nil : repCandidate
        )
    }

    private func makeContextMirror() -> WatchContextSnapshot {
        let activeCardio = activityKind.isCardio ? cardioMetrics : nil
        let activeCandidate = activityKind.isCardio ? nil : repCandidate
        return WatchContextSnapshot(
            sessionID: receipt.syncLedger.linkedSessionID ?? sessionID,
            phaseRaw: phase.phaseRaw,
            elapsedMs: currentElapsedMs(),
            isPaused: phase == .paused,
            heartRateBPM: heartRateBPM,
            activeKcal: activeKcal,
            lastConfirmedReps: receipt.syncLedger.lastConfirmedReps,
            restUntilUTC: receipt.syncLedger.activeRestUntilUTC,
            wearSide: wearSide,
            requestedTelemetryHz: telemetrySummary.requestedRateHz,
            actualTelemetryHz: telemetrySummary.actualRateHz,
            updatedAtUTC: now(),
            activityKind: activityKind,
            distanceMeters: activeCardio?.distanceMeters,
            paceSecondsPerKm: activeCardio?.paceSecondsPerKm,
            candidateReps: activeCandidate?.candidateReps,
            candidatePendingReview: activeCandidate?.isPendingReview
        )
    }

    private func makeControlReply(ok: Bool, errorCode: String?) -> WatchControlReply {
        WatchControlReply(
            ok: ok,
            sessionID: sessionID,
            phaseRaw: phase.phaseRaw,
            elapsedMs: currentElapsedMs(),
            isPaused: phase == .paused,
            linkedSessionID: receipt.syncLedger.linkedSessionID,
            errorCode: errorCode,
            repliedAtUnixMs: nowUnixMs()
        )
    }

    // MARK: - Publishing & Ticker

    private func removeSnapshotObserver(_ key: UUID) {
        snapshotObservers[key] = nil
        refreshTicker()
    }

    private func removeExtrasObserver(_ key: UUID) {
        extrasObservers[key] = nil
    }

    private func publishAll() {
        publishSnapshot()
        publishExtras()
    }

    private func publishSnapshot() {
        let current = makeWorkoutSnapshot()
        for observer in snapshotObservers.values {
            observer.yield(current)
        }
    }

    private func publishExtras() {
        let current = makeExtrasSnapshot()
        for observer in extrasObservers.values {
            observer.yield(current)
        }
    }

    private func publishContextMirror(force: Bool) async {
        await connectivity.publishContextMirror(makeContextMirror(), force: force)
    }

    private func refreshTicker() {
        guard phase == .running, !snapshotObservers.isEmpty else {
            ticker?.cancel()
            ticker = nil
            return
        }
        guard ticker == nil else { return }
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(1))
                } catch {
                    return
                }
                await self?.tickRunningState()
            }
        }
    }

    private func tickRunningState() async {
        guard phase == .running else {
            refreshTicker()
            return
        }
        if activityKind.isCardio && !cardioPoints.isEmpty {
            recomputeCardioMetrics()
            publishExtras()
        }
        publishSnapshot()
        await publishContextMirror(force: false)
    }
}
