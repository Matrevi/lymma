import CoreLocation
import CoreMotion
import Foundation
import TrainingCore

/// 有氧步行/跑步室外定位与计步追踪协议。
/// 仅允许在 `.walking` / `.running` 会话期间启动，力量训练严禁调用。
protocol CardioRouteTracking: Sendable {
    func start(
        activityKind: WorkoutActivityKind,
        startDate: Date,
        onUpdate: @escaping @Sendable ([RouteTrackPoint], Int?, Double?, Bool) -> Void
    )
    func pause()
    func resume()
    func stopAndSnapshot() -> [RouteTrackPoint]
    func stopAndSnapshotLocations() -> ([RouteTrackPoint], [CLLocation])
    func reset()
}

extension CardioRouteTracking {
    func stopAndSnapshotLocations() -> ([RouteTrackPoint], [CLLocation]) {
        (stopAndSnapshot(), [])
    }
}

/// 隔离非 `Sendable` 的 `CLLocationManager` 引用，确保仅在主线程访问与销毁。
private final class LocationManagerProxy: @unchecked Sendable {
    var manager: CLLocationManager?
}

/// 基于 `CLLocationManager` + `CMPedometer` 的真实 Apple Watch 有氧定位与路线采集器。
/// - 严格延迟授权：仅在用户主动开始室外步行/跑步（`start(...)`）时按需请求 `WhenInUse`，启动零弹窗（D01）。
/// - 严格活动隔离：`.strength` 立即返回，绝不初始化或启动定位与计步。
/// - 暂停与结束立即停采定位与计步（D05），记录单调 `elapsedSeconds`（扣除暂停时长）。
/// - 定位拒绝、受限或出错时优雅降级（`isLocationAvailable = false`），绝不崩溃或阻塞保存。
final class CoreLocationRouteTracker: NSObject, CLLocationManagerDelegate, CardioRouteTracking, @unchecked Sendable {
    static let maxHorizontalAccuracyMeters: Double = RouteTrackAnalyzer.maxHorizontalAccuracyMeters
    static let startDateLookbackToleranceSeconds: TimeInterval = 5.0

    private struct State {
        var activityKind: WorkoutActivityKind?
        var isSessionActive = false
        var isRunning = false
        var startDate: Date?
        var activeSegmentStartDate: Date?
        var pausedAt: Date?
        var accumulatedPausedDuration: TimeInterval = 0
        var lastAcceptedElapsedSeconds: Double?
        var points: [RouteTrackPoint] = []
        var locations: [CLLocation] = []
        var hasPedometerSteps = false
        var accumulatedSteps = 0
        var currentSegmentSteps = 0
        var cadenceStepsPerMinute: Double?
        var isLocationAvailable = false
        var onUpdate: (@Sendable ([RouteTrackPoint], Int?, Double?, Bool) -> Void)?

        var totalStepCount: Int? {
            hasPedometerSteps ? (accumulatedSteps + currentSegmentSteps) : nil
        }
    }

    private let lock = NSLock()
    private var state = State()
    private let locationManagerProxy = LocationManagerProxy()
    private var pedometer: CMPedometer?
    private let now: @Sendable () -> Date
    private let enableSystemSensors: Bool

    init(
        now: @escaping @Sendable () -> Date = Date.init,
        enableSystemSensors: Bool = true
    ) {
        self.now = now
        self.enableSystemSensors = enableSystemSensors
        super.init()
    }

    deinit {
        pedometer?.stopUpdates()
        let proxy = locationManagerProxy
        if Thread.isMainThread {
            proxy.manager?.stopUpdatingLocation()
            proxy.manager?.delegate = nil
            proxy.manager = nil
        } else {
            DispatchQueue.main.async {
                proxy.manager?.stopUpdatingLocation()
                proxy.manager?.delegate = nil
                proxy.manager = nil
            }
        }
    }

    // MARK: - CardioRouteTracking

    func start(
        activityKind: WorkoutActivityKind,
        startDate: Date,
        onUpdate: @escaping @Sendable ([RouteTrackPoint], Int?, Double?, Bool) -> Void
    ) {
        // 严格活动隔离：力量训练绝不采集定位或计步。
        guard activityKind.isCardio else { return }

        lock.lock()
        state = State()
        state.activityKind = activityKind
        state.isSessionActive = true
        state.isRunning = true
        state.startDate = startDate
        state.activeSegmentStartDate = startDate
        state.onUpdate = onUpdate
        lock.unlock()

        guard enableSystemSensors else { return }

        startPedometerSegment(from: startDate)
        runOnMain { [weak self] in
            self?.configureAndStartLocationOnMain()
        }
    }

    func pause() {
        let pauseDate = now()
        lock.lock()
        guard state.isSessionActive, state.isRunning else {
            lock.unlock()
            return
        }
        state.isRunning = false
        state.pausedAt = pauseDate
        state.accumulatedSteps += state.currentSegmentSteps
        state.currentSegmentSteps = 0
        state.cadenceStepsPerMinute = nil
        lock.unlock()

        if enableSystemSensors {
            stopPedometerImmediately()
            runOnMain { [weak self] in
                self?.locationManagerProxy.manager?.stopUpdatingLocation()
            }
        }
    }

    func resume() {
        let resumeDate = now()
        lock.lock()
        guard state.isSessionActive, !state.isRunning else {
            lock.unlock()
            return
        }
        if let pausedAt = state.pausedAt {
            let pauseDelta = resumeDate.timeIntervalSince(pausedAt)
            if pauseDelta.isFinite && pauseDelta > 0 {
                state.accumulatedPausedDuration += pauseDelta
            }
            state.pausedAt = nil
        }
        state.activeSegmentStartDate = resumeDate
        state.isRunning = true
        lock.unlock()

        guard enableSystemSensors else { return }

        startPedometerSegment(from: resumeDate)
        runOnMain { [weak self] in
            self?.resumeLocationOnMain()
        }
    }

    func stopAndSnapshot() -> [RouteTrackPoint] {
        stopAndSnapshotLocations().0
    }

    func stopAndSnapshotLocations() -> ([RouteTrackPoint], [CLLocation]) {
        lock.lock()
        state.isRunning = false
        state.isSessionActive = false
        state.pausedAt = nil
        state.onUpdate = nil
        let snapshotPoints = state.points
        let snapshotLocations = state.locations
        lock.unlock()

        if enableSystemSensors {
            stopPedometerImmediately()
            runOnMain { [weak self] in
                self?.locationManagerProxy.manager?.stopUpdatingLocation()
            }
        }

        return (snapshotPoints, snapshotLocations)
    }

    func reset() {
        lock.lock()
        state = State()
        lock.unlock()

        if enableSystemSensors {
            stopPedometerImmediately()
            runOnMain { [weak self] in
                self?.locationManagerProxy.manager?.stopUpdatingLocation()
            }
        }
    }

    // MARK: - CLLocationManagerDelegate

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        handleAuthorizationStatus(status)
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        ingestLocations(locations)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        handleLocationFailure(error)
    }

    // MARK: - Internal Testable Pipeline

    func handleAuthorizationStatus(_ status: CLAuthorizationStatus) {
        var callback: (@Sendable ([RouteTrackPoint], Int?, Double?, Bool) -> Void)?
        var pointsSnapshot: [RouteTrackPoint] = []
        var stepSnapshot: Int?
        var cadenceSnapshot: Double?
        var availableSnapshot = false
        var shouldStartUpdating = false
        var shouldStopUpdating = false

        lock.lock()
        guard state.isSessionActive else {
            lock.unlock()
            return
        }
        switch status {
        case .authorizedWhenInUse, .authorizedAlways:
            state.isLocationAvailable = true
            shouldStartUpdating = state.isRunning
        case .denied, .restricted:
            state.isLocationAvailable = false
            shouldStopUpdating = true
        case .notDetermined:
            state.isLocationAvailable = false
        @unknown default:
            state.isLocationAvailable = false
        }
        callback = state.onUpdate
        pointsSnapshot = state.points
        stepSnapshot = state.totalStepCount
        cadenceSnapshot = state.cadenceStepsPerMinute
        availableSnapshot = state.isLocationAvailable
        lock.unlock()

        if enableSystemSensors {
            if shouldStartUpdating {
                runOnMain { [weak self] in
                    self?.locationManagerProxy.manager?.startUpdatingLocation()
                }
            } else if shouldStopUpdating {
                runOnMain { [weak self] in
                    self?.locationManagerProxy.manager?.stopUpdatingLocation()
                }
            }
        }

        callback?(pointsSnapshot, stepSnapshot, cadenceSnapshot, availableSnapshot)
    }

    func handleLocationFailure(_ error: any Error) {
        let isDenied = (error as? CLError)?.code == .denied

        var callback: (@Sendable ([RouteTrackPoint], Int?, Double?, Bool) -> Void)?
        var pointsSnapshot: [RouteTrackPoint] = []
        var stepSnapshot: Int?
        var cadenceSnapshot: Double?

        lock.lock()
        guard state.isSessionActive else {
            lock.unlock()
            return
        }
        state.isLocationAvailable = false
        callback = state.onUpdate
        pointsSnapshot = state.points
        stepSnapshot = state.totalStepCount
        cadenceSnapshot = state.cadenceStepsPerMinute
        lock.unlock()

        if enableSystemSensors && isDenied {
            runOnMain { [weak self] in
                self?.locationManagerProxy.manager?.stopUpdatingLocation()
            }
        }

        callback?(pointsSnapshot, stepSnapshot, cadenceSnapshot, false)
    }

    func ingestLocations(_ incomingLocations: [CLLocation]) {
        guard !incomingLocations.isEmpty else { return }

        var callback: (@Sendable ([RouteTrackPoint], Int?, Double?, Bool) -> Void)?
        var pointsSnapshot: [RouteTrackPoint] = []
        var stepSnapshot: Int?
        var cadenceSnapshot: Double?
        var shouldEmit = false

        lock.lock()
        guard state.isSessionActive, state.isRunning, let startDate = state.startDate else {
            lock.unlock()
            return
        }

        let minStartTimestamp = startDate.addingTimeInterval(-Self.startDateLookbackToleranceSeconds)
        let segmentFloorTimestamp = state.activeSegmentStartDate?.addingTimeInterval(-1.0)
        let wasLocationAvailable = state.isLocationAvailable
        var addedAny = false

        for location in incomingLocations.sorted(by: { $0.timestamp < $1.timestamp }) {
            let hAcc = location.horizontalAccuracy
            guard hAcc.isFinite, hAcc > 0, hAcc <= Self.maxHorizontalAccuracyMeters else {
                continue
            }
            guard location.timestamp >= minStartTimestamp else {
                continue
            }
            if state.accumulatedPausedDuration > 0,
               let segmentFloorTimestamp,
               location.timestamp < segmentFloorTimestamp {
                // 跳过暂停前残留的缓存定位点，避免污染恢复后的单调时间轴。
                continue
            }

            let lat = location.coordinate.latitude
            let lon = location.coordinate.longitude
            guard lat.isFinite, (-90.0...90.0).contains(lat),
                  lon.isFinite, (-180.0...180.0).contains(lon) else {
                continue
            }

            let rawElapsed = location.timestamp.timeIntervalSince(startDate) - state.accumulatedPausedDuration
            guard rawElapsed.isFinite else { continue }
            let elapsedSeconds = max(0.0, rawElapsed)

            if let lastElapsed = state.lastAcceptedElapsedSeconds, elapsedSeconds <= lastElapsed {
                // 保持严格单调递增的 elapsedSeconds。
                continue
            }

            let altitude = location.altitude.isFinite ? location.altitude : 0.0
            let speed = (location.speed.isFinite && location.speed >= 0) ? location.speed : -1.0

            let trackPoint = RouteTrackPoint(
                elapsedSeconds: elapsedSeconds,
                latitude: lat,
                longitude: lon,
                altitudeMeters: altitude,
                horizontalAccuracyMeters: hAcc,
                speedMetersPerSecond: speed
            )
            state.points.append(trackPoint)
            state.locations.append(location)
            state.lastAcceptedElapsedSeconds = elapsedSeconds
            state.isLocationAvailable = true
            addedAny = true
        }

        if addedAny || (!wasLocationAvailable && state.isLocationAvailable) {
            shouldEmit = true
            callback = state.onUpdate
            pointsSnapshot = state.points
            stepSnapshot = state.totalStepCount
            cadenceSnapshot = state.cadenceStepsPerMinute
        }
        let availableSnapshot = state.isLocationAvailable
        lock.unlock()

        if shouldEmit {
            callback?(pointsSnapshot, stepSnapshot, cadenceSnapshot, availableSnapshot)
        }
    }

    // MARK: - Private System Sensor Helpers

    private func configureAndStartLocationOnMain() {
        let shouldProceed = lock.withLock { state.isSessionActive && state.isRunning }
        guard shouldProceed else { return }

        let manager: CLLocationManager
        if let existing = locationManagerProxy.manager {
            manager = existing
        } else {
            let created = CLLocationManager()
            locationManagerProxy.manager = created
            manager = created
        }

        manager.delegate = self
        manager.activityType = .fitness
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = kCLDistanceFilterNone
        if Self.supportsBackgroundLocationUpdates() {
            manager.allowsBackgroundLocationUpdates = true
        }

        let status = manager.authorizationStatus
        switch status {
        case .notDetermined:
            // 仅在用户主动启动室外步行/跑步时请求定位授权（D01）。
            manager.requestWhenInUseAuthorization()
            handleAuthorizationStatus(.notDetermined)
        case .authorizedWhenInUse, .authorizedAlways:
            handleAuthorizationStatus(status)
        case .denied, .restricted:
            handleAuthorizationStatus(status)
        @unknown default:
            handleAuthorizationStatus(status)
        }
    }

    private func resumeLocationOnMain() {
        let shouldResume = lock.withLock { state.isSessionActive && state.isRunning }
        guard shouldResume else { return }
        guard let manager = locationManagerProxy.manager else {
            configureAndStartLocationOnMain()
            return
        }

        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            manager.startUpdatingLocation()
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            handleAuthorizationStatus(manager.authorizationStatus)
        @unknown default:
            break
        }
    }

    private static func supportsBackgroundLocationUpdates() -> Bool {
        guard let modes = Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String] else {
            return false
        }
        return modes.contains("location")
    }

    private func startPedometerSegment(from startDate: Date) {
        guard CMPedometer.isStepCountingAvailable() else { return }
        let activePedometer: CMPedometer
        lock.lock()
        if let existing = pedometer {
            activePedometer = existing
        } else {
            let created = CMPedometer()
            pedometer = created
            activePedometer = created
        }
        lock.unlock()

        activePedometer.stopUpdates()
        activePedometer.startUpdates(from: startDate) { [weak self] data, error in
            guard let self, error == nil, let data else { return }
            let segmentSteps = max(0, data.numberOfSteps.intValue)
            let cadenceSPM: Double? = data.currentCadence.flatMap { raw in
                let spm = raw.doubleValue * 60.0
                return (spm.isFinite && spm >= 0) ? spm : nil
            }
            self.ingestPedometerUpdate(segmentSteps: segmentSteps, cadenceStepsPerMinute: cadenceSPM)
        }
    }

    private func stopPedometerImmediately() {
        let activePedometer = lock.withLock { pedometer }
        activePedometer?.stopUpdates()
    }

    private func ingestPedometerUpdate(segmentSteps: Int, cadenceStepsPerMinute: Double?) {
        var callback: (@Sendable ([RouteTrackPoint], Int?, Double?, Bool) -> Void)?
        var pointsSnapshot: [RouteTrackPoint] = []
        var stepSnapshot: Int?
        var cadenceSnapshot: Double?
        var availableSnapshot = false

        lock.lock()
        guard state.isSessionActive, state.isRunning else {
            lock.unlock()
            return
        }
        state.hasPedometerSteps = true
        state.currentSegmentSteps = segmentSteps
        state.cadenceStepsPerMinute = cadenceStepsPerMinute
        callback = state.onUpdate
        pointsSnapshot = state.points
        stepSnapshot = state.totalStepCount
        cadenceSnapshot = state.cadenceStepsPerMinute
        availableSnapshot = state.isLocationAvailable
        lock.unlock()

        callback?(pointsSnapshot, stepSnapshot, cadenceSnapshot, availableSnapshot)
    }

    private func runOnMain(_ work: @escaping @Sendable () -> Void) {
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }
}
