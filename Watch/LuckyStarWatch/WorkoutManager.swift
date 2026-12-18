import CoreMotion
import Foundation
import HealthKit
import MotionKit
import WatchKit

/// 训练模式。
struct WorkoutMode: Identifiable, Hashable {
    let id: String
    let title: String
    let symbol: String
    let activity: HKWorkoutActivityType
    let location: HKWorkoutSessionLocationType

    static let all: [WorkoutMode] = [
        .init(id: "strength", title: "力量训练", symbol: "dumbbell.fill", activity: .traditionalStrengthTraining, location: .indoor),
        .init(id: "functional", title: "功能训练", symbol: "figure.cross.training", activity: .functionalStrengthTraining, location: .indoor),
        .init(id: "run", title: "跑步", symbol: "figure.run", activity: .running, location: .outdoor),
        .init(id: "walk", title: "步行", symbol: "figure.walk", activity: .walking, location: .outdoor),
        .init(id: "free", title: "自由运动", symbol: "figure.mixed.cardio", activity: .other, location: .unknown),
    ]

    var kind: SessionKind { SessionKind.of(activity) }

    static func title(for activity: HKWorkoutActivityType) -> String {
        all.first { $0.activity == activity }?.title ?? "训练"
    }
}

extension SessionKind {
    /// 跑步类运动记录地图位移；其余按健身处理（默认原地，记录手部动作）。
    static func of(_ a: HKWorkoutActivityType) -> SessionKind {
        switch a {
        case .running, .walking, .hiking, .cycling, .wheelchairRunPace, .wheelchairWalkPace: return .route
        default: return .motion
        }
    }
}

/// 近 3 秒的波形环形缓冲（约 50 Hz）。
struct LiveWaveform {
    static let capacity = 150
    var acc: [Double] = []
    var gyro: [Double] = []
    var vel: [Double] = []

    mutating func append(acc a: Double, gyro g: Double, vel v: Double) {
        acc.append(a); gyro.append(g); vel.append(v)
        if acc.count > Self.capacity {
            acc.removeFirst(acc.count - Self.capacity)
            gyro.removeFirst(gyro.count - Self.capacity)
            vel.removeFirst(vel.count - Self.capacity)
        }
    }
}

@MainActor
final class WorkoutManager: NSObject, ObservableObject {
    static let shared = WorkoutManager()

    enum Phase { case idle, starting, running, paused, finishing, summary }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var live = LiveSnapshot()
    @Published private(set) var waveform = LiveWaveform()
    @Published private(set) var heartRate = 0.0
    @Published private(set) var activeEnergy = 0.0
    @Published private(set) var steps = 0
    @Published private(set) var cadence = 0.0
    @Published private(set) var lastMeta: SessionMeta?
    @Published var errorMessage: String?
    /// 本次训练的记录方式
    @Published private(set) var kind: SessionKind = .motion
    /// 跑步：GPS 路线统计
    @Published private(set) var routeDistance = 0.0
    @Published private(set) var currentPace = 0.0
    @Published private(set) var averagePace = 0.0
    @Published private(set) var gpsPoints = 0
    @Published private(set) var gpsStatus = "等待定位"
    /// 实时推送到 iPhone 的统计
    @Published private(set) var linkSent = 0
    @Published private(set) var linkDropped = 0

    /// 无感模式：不打断用户，只在组结束时轻触一下（可关闭）
    @Published var hapticOnSetEnd = true

    private(set) var modeTitle = "训练"
    private(set) var startDate: Date?
    private var pedometerDistance = 0.0
    private var healthDistance = 0.0
    var distance: Double { max(pedometerDistance, healthDistance) }

    let healthStore = HKHealthStore()
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?
    private let pedometer = CMPedometer()
    private let recorder = MotionRecorder()
    private var analyzer: LiveMotionAnalyzer?
    private var sessionID = UUID()
    private var rawURL: URL?
    private var heartRates: [Double] = []
    private var tracker: LocationTracker?
    private var routePoints: [RoutePoint] = []
    private var ticker: Timer?
    private var tick = 0

    // MARK: 权限

    func requestAuthorization() async {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let share: Set<HKSampleType> = [HKQuantityType.workoutType(), HKSeriesType.workoutRoute()]
        let read: Set<HKObjectType> = [
            HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned),
            HKQuantityType(.distanceWalkingRunning), HKQuantityType(.stepCount),
            HKObjectType.activitySummaryType(), HKQuantityType.workoutType(), HKSeriesType.workoutRoute(),
        ]
        try? await healthStore.requestAuthorization(toShare: share, read: read)
    }

    // MARK: 开始 / 暂停 / 结束

    func start(mode: WorkoutMode) async {
        let config = HKWorkoutConfiguration()
        config.activityType = mode.activity
        config.locationType = mode.location
        await start(configuration: config)
    }

    /// 也会被 iPhone 端远程唤起（WKApplicationDelegate.handle(_:)）调用。
    func start(configuration: HKWorkoutConfiguration) async {
        guard phase == .idle || phase == .summary else { return }
        phase = .starting
        errorMessage = nil
        await requestAuthorization()

        do {
            let session = try HKWorkoutSession(healthStore: healthStore, configuration: configuration)
            let builder = session.associatedWorkoutBuilder()
            builder.dataSource = HKLiveWorkoutDataSource(healthStore: healthStore, workoutConfiguration: configuration)
            session.delegate = self
            builder.delegate = self
            self.session = session
            self.builder = builder

            let start = Date()
            session.startActivity(with: start)
            try await builder.beginCollection(at: start)

            startDate = start
            modeTitle = WorkoutMode.title(for: configuration.activityType)
            kind = SessionKind.of(configuration.activityType)
            resetLiveState()
            lastCrownTowardHand = Self.crownTowardHand()
            if kind == .motion { try startMotion() } else { startRoute(from: start) }
            startPedometer(from: start)
            LiveLinkSender.shared.begin(.init(id: sessionID, kind: kind, title: modeTitle, startDate: start,
                                              sampleRate: kind == .motion ? LiveLink.streamRate : 0,
                                              crownTowardHand: lastCrownTowardHand))
            LiveStreamer.shared.sendInterval = 0.5   // 原始数据已全量推送，摘要包降到 2 Hz
            startTicker()
            phase = .running
        } catch {
            errorMessage = "无法开始训练：\(error.localizedDescription)"
            phase = .idle
        }
    }

    func togglePause() {
        guard let session else { return }
        if phase == .running { session.pause() } else if phase == .paused { session.resume() }
    }

    func end() {
        guard phase == .running || phase == .paused else { return }
        phase = .finishing
        session?.end()
    }

    // MARK: iPhone 远程指令（LiveLink.Command）

    var watchStatus: LiveLink.WatchStatus {
        let st: LiveLink.WatchStatus.State = switch phase {
        case .idle: .idle
        case .starting: .starting
        case .running: .running
        case .paused: .paused
        case .finishing: .finishing
        case .summary: .summary
        }
        let active = phase != .idle
        return LiveLink.WatchStatus(ok: true, state: st, session: active ? sessionID : nil, kind: active ? kind : nil,
                                    title: active ? modeTitle : nil,
                                    elapsed: startDate.map { Date().timeIntervalSince($0) } ?? 0)
    }

    func handle(_ cmd: LiveLink.Command) async -> LiveLink.WatchStatus {
        print("[LS-CMD] 收到 iPhone 指令：\(cmd.rawValue)")
        func fail(_ msg: String) -> LiveLink.WatchStatus { var s = watchStatus; s.ok = false; s.error = msg; return s }
        switch cmd {
        case .status:
            return watchStatus
        case .pause:
            guard phase == .running else { return fail(phase == .paused ? "已经是暂停状态" : "没有进行中的训练") }
            togglePause()
            await waitPhase { $0 == .paused }
        case .resume:
            guard phase == .paused else { return fail("训练没有暂停") }
            togglePause()
            await waitPhase { $0 == .running }
        case .end:
            guard phase == .running || phase == .paused else { return fail("没有进行中的训练") }
            end()
        }
        return watchStatus
    }

    /// 暂停 / 继续由 HealthKit 异步回调改变状态，最多等 1.5 秒再回复 iPhone。
    private func waitPhase(_ ok: (Phase) -> Bool) async {
        for _ in 0..<15 where !ok(phase) { try? await Task.sleep(for: .milliseconds(100)) }
    }

    func dismissSummary() {
        phase = .idle
    }

    // MARK: 采集

    private func resetLiveState() {
        live = LiveSnapshot()
        waveform = LiveWaveform()
        heartRate = 0; activeEnergy = 0; steps = 0; cadence = 0
        pedometerDistance = 0; healthDistance = 0
        heartRates = []
        routePoints = []; routeDistance = 0; currentPace = 0; averagePace = 0; gpsPoints = 0; gpsStatus = "等待定位"
        linkSent = 0; linkDropped = 0; tick = 0
        sessionID = UUID()
    }

    private static func crownTowardHand() -> Bool {
        let device = WKInterfaceDevice.current()
        return (device.wristLocation == .left && device.crownOrientation == .right)
            || (device.wristLocation == .right && device.crownOrientation == .left)
    }

    /// 每秒：推送心率 / 步数等指标；每 2 秒：推送新的 GPS 点。
    private func startTicker() {
        ticker?.invalidate()
        ticker = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.onTick() }
        }
    }

    private func onTick() {
        tick += 1
        var st = LiveLink.Stats()
        st.elapsed = startDate.map { Date().timeIntervalSince($0) } ?? 0
        st.heartRate = heartRate; st.steps = steps; st.distance = distance; st.cadence = cadence; st.energy = activeEnergy
        st.reps = live.repCount; st.sets = live.setCount; st.inSet = live.inSet
        LiveLinkSender.shared.send(stats: st)
        if kind == .route, tick % 2 == 0 { LiveLinkSender.shared.flushRoute() }
        let ls = LiveLinkSender.shared.stats
        linkSent = ls.sent; linkDropped = ls.dropped
    }

    private func startRoute(from start: Date) {
        let t = LocationTracker()
        t.onPoints = { [weak self] pts in
            guard let self else { return }
            self.routePoints += pts
            LiveLinkSender.shared.offer(route: pts)
            let sum = RouteAnalyzer.summarize(self.routePoints)
            self.routeDistance = sum.distance
            self.averagePace = sum.averagePace
            self.currentPace = RouteAnalyzer.recentPace(self.routePoints)
            self.gpsPoints = self.routePoints.count
            self.gpsStatus = String(format: "GPS 精度 %.0f m", pts.last?.hAcc ?? 0)
        }
        t.onStatus = { [weak self] s in self?.gpsStatus = s }
        t.start(healthStore: healthStore, startDate: start)
        tracker = t
        print("[LS-WORKOUT] 开始 \(modeTitle)（地图位移模式，不记录手部轨迹）")
    }

    private func startMotion() throws {
        guard recorder.isAvailable else { throw NSError(domain: "LuckyStar", code: 1, userInfo: [NSLocalizedDescriptionKey: "此设备不支持运动传感器"]) }
        let url = PhoneConnector.outbox.appendingPathComponent("\(sessionID.uuidString).raw")
        rawURL = url
        PhoneConnector.shared.activeRaw = url
        let crownTowardHand = lastCrownTowardHand

        try recorder.start(writingTo: url, preferHighRate: true)
        print("[LS-WORKOUT] 开始 \(modeTitle) 采样 \(Int(recorder.sampleRate))Hz 高频:\(recorder.isHighRate) 文件:\(url.lastPathComponent)")
        let analyzer = LiveMotionAnalyzer(sampleRate: recorder.sampleRate, crownTowardHand: crownTowardHand)
        self.analyzer = analyzer

        // 采集线程：逐帧实时分析；每 ~0.1 s 把快照推到主线程刷新界面
        let uiEvery = max(1, Int(recorder.sampleRate / 10))
        let waveEvery = max(1, Int(recorder.sampleRate / 50))
        var counter = 0
        var pendingWave: [(Double, Double, Double)] = []
        var meter = RateMeter()
        recorder.onSample = { [weak self] s in
            LiveLinkSender.shared.offer(s)
            let counted = analyzer.process(s)
            meter.tick(s.t)
            LiveStreamer.shared.offer(mode: "workout", sample: s, rate: meter.rate, snapshot: analyzer.snapshot)
            if counted {
                print(String(format: "[LS-REP] 第%d次 t=%.2fs 峰值加速度 %.1f m/s² 峰值速度 %.2f m/s",
                             analyzer.snapshot.repCount, s.t, analyzer.snapshot.lastRepPeakAccel, analyzer.snapshot.lastRepPeakVelocity))
            }
            counter += 1
            if counter % waveEvery == 0 {
                pendingWave.append((s.userAcceleration.length, s.rotationRate.length * 180 / .pi, analyzer.snapshot.currentVelocity))
            }
            if counter % uiEvery == 0 || counted {
                let snap = analyzer.snapshot
                let wave = pendingWave
                pendingWave.removeAll(keepingCapacity: true)
                DispatchQueue.main.async {
                    guard let self else { return }
                    let setEnded = snap.setCount > self.live.setCount
                    self.live = snap
                    for w in wave { self.waveform.append(acc: w.0, gyro: w.1, vel: w.2) }
                    if setEnded, self.hapticOnSetEnd { WKInterfaceDevice.current().play(.click) }
                }
            }
        }
    }

    private var lastCrownTowardHand = true

    private func startPedometer(from date: Date) {
        guard CMPedometer.isStepCountingAvailable() else { return }
        pedometer.startUpdates(from: date) { [weak self] data, _ in
            guard let data else { return }
            DispatchQueue.main.async {
                guard let self else { return }
                self.steps = data.numberOfSteps.intValue
                if let d = data.distance?.doubleValue { self.pedometerDistance = d }
                if let c = data.currentCadence?.doubleValue { self.cadence = c * 60 }
                LiveStreamer.shared.updateContext(steps: self.steps, distance: self.distance, heartRate: self.heartRate)
            }
        }
    }

    // MARK: 收尾

    private func finish(at endDate: Date) async {
        ticker?.invalidate(); ticker = nil
        LiveStreamer.shared.sendInterval = 0.1
        if kind == .motion {
            recorder.onSample = nil
            recorder.stop()
            analyzer?.finish()
            if let snap = analyzer?.snapshot { live = snap }
        }
        tracker?.stop()
        pedometer.stopUpdates()

        var workout: HKWorkout?
        if let builder {
            try? await builder.endCollection(at: endDate)
            workout = try? await builder.finishWorkout()
        }
        await tracker?.attach(to: workout)
        let routeSummary = RouteAnalyzer.summarize(routePoints)

        // 健身：200 Hz 原始文件降到 15 Hz 再压缩传给 iPhone（流式处理，放到后台避免卡住界面）
        var packed: (url: URL, count: Int)?
        if kind == .motion, let raw = rawURL {
            let id = sessionID
            packed = await Task.detached(priority: .utility) { () -> (url: URL, count: Int)? in
                let out = PhoneConnector.outbox.appendingPathComponent("\(id.uuidString).lsms")
                guard let r = try? MotionDownsampler.downsampleFile(at: raw),
                      let zipped = try? MotionSampleCodec.compress(r.data),
                      (try? zipped.write(to: out)) != nil else { return nil }
                print("[LS-WORKOUT] 完整文件降采样 \(r.sourceCount) 帧（\(Int(r.sourceRate)) Hz）→ \(r.count) 帧（\(Int(LiveLink.fileRate)) Hz），压缩后 \(zipped.count / 1024) KB")
                try? FileManager.default.removeItem(at: raw)
                return (out, r.count)
            }.value
            PhoneConnector.shared.activeRaw = nil
        }

        var meta = SessionMeta(
            id: sessionID,
            startDate: startDate ?? endDate, endDate: endDate,
            sampleRate: kind == .motion ? (packed != nil ? LiveLink.fileRate : recorder.sampleRate) : 0,
            sampleCount: kind == .motion ? (packed?.count ?? recorder.sampleCount) : routePoints.count,
            activityName: modeTitle, steps: steps, distanceMeters: max(distance, routeSummary.distance),
            activeEnergyKcal: activeEnergy,
            averageHeartRate: heartRates.isEmpty ? nil : heartRates.reduce(0, +) / Double(heartRates.count),
            maxHeartRate: heartRates.max(),
            liveRepCount: live.repCount, crownTowardHand: lastCrownTowardHand,
            isHighRate: kind == .motion && recorder.isHighRate, kind: kind
        )
        if kind == .motion { meta.captureRate = recorder.sampleRate }
        lastMeta = meta
        LiveLinkSender.shared.end(meta: meta)
        print("[LS-WORKOUT] 结束 时长 \(Int(meta.duration))s 帧数 \(meta.sampleCount) 实时计次 \(meta.liveRepCount) 步数 \(meta.steps) 距离 \(Int(meta.distanceMeters))m")

        if kind == .route {
            let out = PhoneConnector.outbox.appendingPathComponent("\(sessionID.uuidString).lsroute")
            if (try? JSONEncoder().encode(routePoints).write(to: out)) != nil {
                print("[LS-WORKOUT] 路线 \(routePoints.count) 点 \(Int(routeSummary.distance)) m，开始传给 iPhone")
                PhoneConnector.shared.send(dataURL: out, meta: meta)
            }
        } else if let packed {
            print("[LS-WORKOUT] 开始传给 iPhone：\(packed.url.lastPathComponent)")
            PhoneConnector.shared.send(dataURL: packed.url, meta: meta)
        } else if rawURL != nil {
            // 降采样失败：保留 .raw，下次启动时由 PhoneConnector 修复后再同步
            print("[LS-WORKOUT] 完整文件处理失败，已保留原始数据，下次启动重试")
        }
        tracker = nil
        rawURL = nil

        WKInterfaceDevice.current().play(.success)
        session = nil
        builder = nil
        analyzer = nil
        phase = .summary
    }
}

// MARK: - HKWorkoutSessionDelegate

extension WorkoutManager: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
                                    from fromState: HKWorkoutSessionState, date: Date) {
        Task { @MainActor in
            switch toState {
            case .running: if self.phase == .paused { self.phase = .running }
            case .paused: self.phase = .paused
            case .ended: await self.finish(at: date)
            default: break
            }
        }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        Task { @MainActor in self.errorMessage = error.localizedDescription }
    }
}

// MARK: - HKLiveWorkoutBuilderDelegate

extension WorkoutManager: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        var hr: Double?, energy: Double?, dist: Double?
        for type in collectedTypes {
            guard let qt = type as? HKQuantityType, let stats = workoutBuilder.statistics(for: qt) else { continue }
            switch qt {
            case HKQuantityType(.heartRate):
                hr = stats.mostRecentQuantity()?.doubleValue(for: .count().unitDivided(by: .minute()))
            case HKQuantityType(.activeEnergyBurned):
                energy = stats.sumQuantity()?.doubleValue(for: .kilocalorie())
            case HKQuantityType(.distanceWalkingRunning):
                dist = stats.sumQuantity()?.doubleValue(for: .meter())
            default: break
            }
        }
        Task { @MainActor in
            if let hr { self.heartRate = hr; self.heartRates.append(hr) }
            if let energy { self.activeEnergy = energy }
            if let dist { self.healthDistance = dist }
            LiveStreamer.shared.updateContext(steps: self.steps, distance: self.distance, heartRate: self.heartRate)
        }
    }
}
