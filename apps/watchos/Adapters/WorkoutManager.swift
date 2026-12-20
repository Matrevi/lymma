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
        .init(id: "run", title: "跑步", symbol: "figure.run", activity: .running, location: .outdoor),
        .init(id: "free", title: "自由运动", symbol: "figure.mixed.cardio", activity: .other, location: .unknown),
    ]

    var kind: SessionKind { SessionKind.of(activity) }

    static func title(for activity: HKWorkoutActivityType) -> String {
        // 步行已并入跑步；旧版 iPhone 仍可能发来 .walking
        if activity == .walking { return "跑步" }
        // 功能训练已去掉入口；旧版 iPhone 仍可能发来，按力量训练处理
        if activity == .functionalStrengthTraining { return "力量训练" }
        return all.first { $0.activity == activity }?.title ?? "训练"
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

/// 刚结束的一组（界面弹出完成图标用）。
struct CompletedSet: Identifiable, Equatable, Sendable {
    let id = UUID()
    let number: Int
    let reps: Int
}

/// 计步器每次恢复都从零开始。保留每个有效区间的实时值，供结束补查失败时单独回退。
struct WorkoutRouteSegments {
    struct Segment {
        let interval: DateInterval
        let steps: Int
        let meters: Double

        func resolved(with query: (steps: Int, meters: Double?)?) -> (steps: Int, meters: Double) {
            guard let query, query.steps >= 0 else { return (steps, meters) }
            let distance = query.meters ?? 0
            return (query.steps, distance.isFinite && distance > 0 ? distance : meters)
        }
    }

    private(set) var finished: [Segment] = []
    private var start: Date?
    private var steps = 0
    private var meters = 0.0
    var liveSteps: Int { finished.reduce(steps) { $0 + $1.steps } }
    var liveMeters: Double { finished.reduce(meters) { $0 + $1.meters } }

    mutating func begin(at date: Date) {
        guard start == nil else { return }
        start = date
    }

    mutating func receive(steps: Int, meters: Double?, since date: Date) -> Bool {
        guard start == date, steps >= 0 else { return false }
        self.steps = steps
        if let meters, meters.isFinite, meters >= 0 { self.meters = meters }
        return true
    }

    mutating func close(at date: Date) {
        guard let start else { return }
        if date > start {
            finished.append(Segment(interval: DateInterval(start: start, end: date), steps: steps, meters: meters))
        }
        self.start = nil
        steps = 0
        meters = 0
    }

    /// 暂停前后 GPS 点不相邻，不能把暂停期间的位移当作跑步距离。
    func gpsDistance(_ points: [RoutePoint], from origin: Date) -> Double {
        var intervals = finished.map(\.interval)
        if let start { intervals.append(DateInterval(start: start, end: .distantFuture)) }
        return intervals.reduce(0) { total, interval in
            let offsets = interval.start.timeIntervalSince(origin)...interval.end.timeIntervalSince(origin)
            return total + RouteAnalyzer.summarize(points.filter { offsets.contains($0.t) }).distance
        }
    }
}

/// 在首个挂起点之前认领收尾。只保留弱引用，避免跨训练持有系统会话。
struct WorkoutFinishGate {
    private weak var finishing: AnyObject?

    mutating func begin(callback: AnyObject, current: AnyObject?) -> Bool {
        guard callback === current, callback !== finishing else { return false }
        finishing = callback
        return true
    }
}

struct WorkoutSaveResult {
    let healthConfirmed: Bool
    let historySaved: Bool
    var transferStaged = true
    var complete: Bool { healthConfirmed && historySaved && transferStaged }
    var message: String {
        let health = healthConfirmed ? "已存到 Apple 健康" : "Apple 健康保存未确认，请先核对记录"
        let local = historySaved ? health : health + "。手表历史未保存"
        return transferStaged ? local : local + "。同步文件未就绪"
    }
}

/// 跨采集线程与主线程的轻量一次性标志，用于手动「完成本组」后在采集线程重置分析器组内状态。
private final class ManualSetResetFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var pending = false

    func request() {
        lock.withLock { pending = true }
    }

    func clear() {
        lock.withLock { pending = false }
    }

    func consume() -> Bool {
        lock.withLock {
            guard pending else { return false }
            pending = false
            return true
        }
    }
}

@MainActor
final class WorkoutManager: NSObject, ObservableObject {
    static let shared = WorkoutManager()

    enum Phase { case idle, starting, running, paused, finishing, summary }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var live = LiveSnapshot()
    /// 本次休息的起点。界面按真实时钟计算休息时间，不依赖传感器数据刷新。
    @Published private(set) var restStartDate: Date?
    /// 最近结束的一组；界面据此弹出完成图标。
    @Published private(set) var completedSet: CompletedSet?
    @Published private(set) var waveform = LiveWaveform()
    @Published private(set) var heartRate = 0.0
    @Published private(set) var activeEnergy = 0.0
    @Published private(set) var steps = 0
    @Published private(set) var cadence = 0.0
    @Published private(set) var lastMeta: SessionMeta?
    /// 训练结束后总结页用的数据（只在内存里，下次开始训练时清除）
    @Published private(set) var recap: WorkoutRecap?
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

    /// 跑步目标距离（米，iPhone 设定；nil 表示不设）
    @Published private(set) var runTargetMeters: Double? = WorkoutManager.storedRunTarget()
    /// 是否已达成目标（每次训练只提示一次）
    @Published private(set) var goalReached = false
    /// 最近一次 GPS 点的水平精度（米）；还没有定位点为 nil
    @Published private(set) var gpsAccuracy: Double?

    /// 无感模式：不打断用户，只在组结束时轻触一下（可关闭）
    @Published var hapticOnSetEnd = true
    /// 组间休息自动判定模式（持久化于 UserDefaults）
    @Published var restDetectionMode: RestDetectionMode {
        didSet {
            UserDefaults.standard.set(restDetectionMode.rawValue, forKey: Self.restDetectionModeDefaultsKey)
            restTracker.mode = restDetectionMode
        }
    }
    /// 已完成的组数（结合手动结组与水位线去重）
    @Published private(set) var completedSetsCount = 0
    /// 当前组已计次数（基于完成水位线，手动结组后立即归零）
    @Published private(set) var displayedRepsInSet = 0
    /// 当前是否处于组间休息态
    @Published private(set) var isInRest = false
    /// 手表本地保存的最近训练回看列表（按结束时间倒序，最多 20 条）
    @Published private(set) var recentHistory: [WatchWorkoutHistoryItem] = []
    /// 本地历史存储是否检测到损坏文件（不自动覆盖原件，待用户确认清空）
    @Published private(set) var historyStoreDamaged = false

    private(set) var modeTitle = "训练"
    private(set) var startDate: Date?
    private var pedometerDistance = 0.0
    private var routeSegments = WorkoutRouteSegments()
    private var healthDistance = 0.0
    /// 实时与结束时共用同一套来源，避免手腕晃动计入力量训练的步数、距离或次数。
    nonisolated static func activityStats(kind: SessionKind, setReps: [Int], currentReps: Int,
                                          steps: Int, health: Double, route: Double, pedometer: Double) -> LiveLink.Stats {
        var stats = LiveLink.Stats()
        if kind == .route {
            stats.steps = steps
            stats.distance = preferredDistance(health: health, route: route, pedometer: pedometer)
        } else {
            stats.sets = setReps.count
            stats.reps = setReps.reduce(0, +) + currentReps
            stats.inSet = currentReps > 0
        }
        return stats
    }

    private var currentStats: LiveLink.Stats {
        Self.activityStats(kind: kind, setReps: setRepsHistory, currentReps: displayedRepsInSet,
                           steps: steps, health: healthDistance, route: routeDistance, pedometer: pedometerDistance)
    }

    var countedReps: Int { currentStats.reps }

    /// 依次取 HealthKit 步行跑步距离、GPS 轨迹距离、计步距离中第一个大于零的值。
    /// 各来源误差方向不同，取最大值会系统性偏大。
    nonisolated static func preferredDistance(health: Double, route: Double, pedometer: Double,
                                              finalHealth: Double? = nil) -> Double {
        for value in [finalHealth ?? 0, health, route, pedometer] where value.isFinite && value > 0 { return value }
        return 0
    }

    let healthStore = HKHealthStore()
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?
    private let pedometer = CMPedometer()
    private let recorder = MotionRecorder()
    private var analyzer: LiveMotionAnalyzer?
    private let manualSetResetFlag = ManualSetResetFlag()
    private var restTracker: WorkoutRestTracker
    private let historyStore = WorkoutHistoryStore()
    private var sessionID = UUID()
    private var rawURL: URL?
    private var heartRates: [Double] = []
    private var tracker: LocationTracker?
    private var routePoints: [RoutePoint] = []
    private var ticker: Timer?
    private var tick = 0
    private var goalNotified = false
    private var finishGate = WorkoutFinishGate()
    @Published private(set) var saveResult: WorkoutSaveResult?
    private var setRepsHistory: [Int] = []
    private var pausedAccum: TimeInterval = 0
    private var pausedAt: Date?
    private var endedAt: Date?

    private static let restDetectionModeDefaultsKey = "lymma.restDetectionMode"

    private static func storedRestDetectionMode() -> RestDetectionMode {
        UserDefaults.standard.string(forKey: restDetectionModeDefaultsKey)
            .flatMap(RestDetectionMode.init(rawValue:)) ?? .standard
    }

    override init() {
        let initialMode = Self.storedRestDetectionMode()
        _restDetectionMode = Published(initialValue: initialMode)
        restTracker = WorkoutRestTracker(mode: initialMode)
        super.init()
        reloadHistory()
    }

    /// 跑步页显示的已跑距离：与结束时写入记录的取值一致。
    var runDistance: Double { currentStats.distance }

    /// 已用时间，不含暂停。
    func elapsed(at date: Date) -> TimeInterval {
        guard phase != .idle, phase != .starting, let start = startDate else { return 0 }
        return Self.activeDuration(start: start, through: date, endedAt: endedAt,
                                   pausedAccum: pausedAccum, pausedAt: pausedAt)
    }

    nonisolated static func activeDuration(start: Date, through date: Date, endedAt: Date?,
                                          pausedAccum: TimeInterval, pausedAt: Date?) -> TimeInterval {
        let end = endedAt ?? date
        let pausedNow = pausedAt.map { max(0, end.timeIntervalSince($0)) } ?? 0
        return max(0, end.timeIntervalSince(start) - pausedAccum - pausedNow)
    }

    private static let restTargetDefaultsKey = "lymma.restTargetSeconds"

    /// 组间休息倒计时的目标时长（秒），默认 60；存储值不合法时回到默认。
    var restTargetSeconds: Double {
        let stored = UserDefaults.standard.object(forKey: Self.restTargetDefaultsKey) as? Double
        return RestCountdown.sanitizedTarget(stored)
    }

    /// 当前组间休息时长，不含暂停。
    func restElapsed(at date: Date) -> TimeInterval {
        restTracker.restElapsed(at: date)
    }

    var canCompleteSetManually: Bool {
        kind == .motion && (phase == .running || phase == .paused) && displayedRepsInSet > 0
    }

    var canEndRestManually: Bool {
        kind == .motion && (phase == .running || phase == .paused) && isInRest
    }

    func completeCurrentSetManually() {
        guard canCompleteSetManually else { return }
        manualSetResetFlag.request()
        let update = restTracker.completeCurrentSetManually(at: Date())
        syncRestTrackerState()
        applyRestTrackerUpdate(update)
    }

    func endRestManually() {
        guard canEndRestManually else { return }
        restTracker.endRestManually()
        syncRestTrackerState()
    }

    func reloadHistory() {
        do {
            recentHistory = try historyStore.load()
            historyStoreDamaged = false
        } catch HistoryStoreError.damagedStore {
            recentHistory = []
            historyStoreDamaged = true
        } catch {
            print("[LS-HISTORY] 读取本地历史失败")
        }
    }

    func deleteHistoryItem(id: UUID) {
        do {
            recentHistory = try historyStore.delete(id: id)
            historyStoreDamaged = false
        } catch HistoryStoreError.damagedStore {
            recentHistory = []
            historyStoreDamaged = true
        } catch {
            print("[LS-HISTORY] 删除历史记录失败")
        }
    }

    func resetDamagedHistory() {
        do {
            try historyStore.resetDamagedStore()
            recentHistory = []
            historyStoreDamaged = false
        } catch {
            print("[LS-HISTORY] 清空损坏历史失败")
        }
    }

    private func syncRestTrackerState() {
        if completedSetsCount != restTracker.completedSetsCount { completedSetsCount = restTracker.completedSetsCount }
        if displayedRepsInSet != restTracker.displayedRepsInSet { displayedRepsInSet = restTracker.displayedRepsInSet }
        if isInRest != restTracker.isInRest { isInRest = restTracker.isInRest }
        if restStartDate != restTracker.restStartDate { restStartDate = restTracker.restStartDate }
    }

    private func applyRestTrackerUpdate(_ update: RestTrackerUpdate) {
        if let reps = update.finalizedSetReps {
            setRepsHistory.append(reps)
        }
        if let set = update.completedSet {
            completedSet = set
            if hapticOnSetEnd { WKInterfaceDevice.current().play(.click) }
        }
    }

    // MARK: 跑步目标距离

    private static let runTargetDefaultsKey = "lymma.runTargetMeters"

    static func storedRunTarget() -> Double? {
        let v = UserDefaults.standard.double(forKey: runTargetDefaultsKey)
        return v > 0 && v <= LiveLink.maxRunTargetMeters ? v : nil
    }

    /// iPhone 发来的目标距离（米）；0 或无效表示不设。训练中收到立即生效。
    func setRunTarget(meters: Double) {
        let target = meters > 0 && meters <= LiveLink.maxRunTargetMeters ? meters : nil
        runTargetMeters = target
        UserDefaults.standard.set(target ?? 0, forKey: Self.runTargetDefaultsKey)
        // 目标改大回到未达成；已达成过的不重复提示
        if let target, runDistance < target { goalNotified = false; goalReached = false }
        evaluateGoal()
    }

    private func evaluateGoal() {
        guard kind == .route, phase == .running || phase == .paused || phase == .starting,
              let target = runTargetMeters else { goalReached = false; return }
        let reached = runDistance >= target
        goalReached = reached
        if reached, !goalNotified {
            goalNotified = true
            WKInterfaceDevice.current().play(.success)
        }
    }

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
        saveResult = nil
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
            // 会话在启动过程中已经失败（失败回调先到）：不能再当作成功去走后面的流程
            if errorMessage != nil { throw NSError(domain: "Lymma", code: 2, userInfo: [NSLocalizedDescriptionKey: "训练会话启动失败"]) }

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
            if errorMessage == nil { errorMessage = Self.startErrorText(error) }   // 失败回调已写了提示就保留
            abortStart()
            phase = .idle
        }
    }

    /// 开始失败的中文提示。系统错误多是英文原文，不直接给用户看；详情写到日志。
    private static func startErrorText(_ error: Error) -> String {
        let ns = error as NSError
        print("[LS-WORKOUT] 开始失败：\(ns.domain) \(ns.code)")
        if ns.domain == "Lymma" { return "无法开始训练：\(ns.localizedDescription)" }   // 我们自己的中文提示
        if ns.domain == HKError.errorDomain, let code = HKError.Code(rawValue: ns.code) {
            switch code {
            case .errorAuthorizationDenied, .errorAuthorizationNotDetermined, .errorRequiredAuthorizationDenied:
                return "没有「健康」权限。请在 iPhone 的「健康」里允许 Lymma 记录训练。"
            default: break
            }
        }
        return "无法开始训练，请稍后再试。"
    }

    /// 开始失败后的清理：结束已经启动的系统训练会话，停止已启动的采集，丢弃残留文件。
    /// 否则界面回到开始页，但系统里的训练仍在后台运行（持续用心率与定位，再点开始还会开出第二个）。
    private func abortStart() {
        ticker?.invalidate(); ticker = nil
        recorder.onSample = nil
        recorder.stop()
        tracker?.stop(); tracker = nil
        pedometer.stopUpdates()
        PhoneConnector.shared.activeRaw = nil
        if let raw = rawURL { try? FileManager.default.removeItem(at: raw); rawURL = nil }
        session?.end()
        builder?.discardWorkout()
        session = nil; builder = nil; analyzer = nil
        startDate = nil
    }

    func togglePause() {
        guard let session else { return }
        if phase == .running { session.pause() } else if phase == .paused { session.resume() }
    }

    func end() {
        guard phase == .running || phase == .paused else { return }
        phase = .finishing
        recorder.setPaused(true)
        tracker?.setPaused(true, at: Date())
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
                                    elapsed: elapsed(at: Date()))
    }

    nonisolated static func canEnd(phase: Phase, current: UUID, requested: UUID?) -> Bool {
        (phase == .running || phase == .paused) && (requested == nil || requested == current)
    }

    func handle(_ cmd: LiveLink.Command, requestedSession: UUID?) async -> LiveLink.WatchStatus {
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
            // 核对与结束之间不让出主 actor，避免查询后换场误停下一场。
            guard Self.canEnd(phase: phase, current: sessionID, requested: requestedSession) else {
                return fail("当前运动已变化，请重新核对。")
            }
            end()
        }
        return watchStatus
    }

    /// 暂停 / 继续由 HealthKit 异步回调改变状态，最多等 1.5 秒再回复 iPhone。
    private func waitPhase(_ ok: (Phase) -> Bool) async {
        for _ in 0..<15 where !ok(phase) { try? await Task.sleep(for: .milliseconds(100)) }
    }

    /// 退出总结页。只在总结页时生效，连点或迟到的点按不会影响之后的训练。
    func dismissSummary() {
        guard phase == .summary else { return }
        lastSummaryDismiss = Date()
        phase = .idle
    }

    private var lastSummaryDismiss = Date.distantPast

    /// 开始页的按钮是否接受点按：退出总结页后 0.8 秒内忽略，防止连点的第二下误开始训练。
    var acceptsStartTap: Bool { Date().timeIntervalSince(lastSummaryDismiss) > 0.8 }

    // MARK: 采集

    private func resetLiveState() {
        live = LiveSnapshot()
        manualSetResetFlag.clear()
        restTracker.reset()
        restTracker.mode = restDetectionMode
        completedSetsCount = 0
        displayedRepsInSet = 0
        isInRest = false
        restStartDate = nil
        completedSet = nil
        waveform = LiveWaveform()
        heartRate = 0; activeEnergy = 0; steps = 0; cadence = 0
        pedometerDistance = 0; healthDistance = 0
        routeSegments = WorkoutRouteSegments()
        heartRates = []
        routePoints = []; routeDistance = 0; currentPace = 0; averagePace = 0; gpsPoints = 0; gpsStatus = "等待定位"
        linkSent = 0; linkDropped = 0; tick = 0
        goalNotified = false; goalReached = false; gpsAccuracy = nil
        setRepsHistory = []; recap = nil
        pausedAccum = 0; pausedAt = nil; endedAt = nil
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
        guard phase == .running || phase == .paused else { return }
        tick += 1
        var st = currentStats
        st.elapsed = elapsed(at: Date())
        st.heartRate = heartRate
        st.cadence = kind == .route ? cadence : 0
        st.energy = activeEnergy
        LiveLinkSender.shared.send(stats: st)
        evaluateGoal()
        if kind == .route, tick % 2 == 0 { LiveLinkSender.shared.flushRoute() }
        let ls = LiveLinkSender.shared.stats
        linkSent = ls.sent; linkDropped = ls.dropped
    }

    private func startRoute(from start: Date) {
        let t = LocationTracker()
        let recordingID = sessionID
        t.onPoints = { [weak self] pts in
            guard let self, self.sessionID == recordingID, self.phase == .running else { return }
            self.routePoints += pts
            LiveLinkSender.shared.offer(route: pts)
            let sum = RouteAnalyzer.summarize(self.routePoints)
            self.routeDistance = self.routeSegments.finished.isEmpty
                ? sum.distance : self.routeSegments.gpsDistance(self.routePoints, from: start)
            self.averagePace = sum.averagePace
            self.currentPace = RouteAnalyzer.recentPace(self.routePoints)
            self.gpsPoints = self.routePoints.count
            self.gpsAccuracy = pts.last?.hAcc
            self.gpsStatus = String(format: "GPS 精度 %.0f m", pts.last?.hAcc ?? 0)
        }
        t.onStatus = { [weak self] status in
            guard let self, self.sessionID == recordingID else { return }
            self.gpsStatus = status
        }
        t.start(healthStore: healthStore, startDate: start)
        tracker = t
    }

    private func startMotion() throws {
        guard recorder.isAvailable else { throw NSError(domain: "Lymma", code: 1, userInfo: [NSLocalizedDescriptionKey: "此设备不支持运动传感器"]) }
        let url = PhoneConnector.outbox.appendingPathComponent("\(sessionID.uuidString).raw")
        rawURL = url
        PhoneConnector.shared.activeRaw = url
        let crownTowardHand = lastCrownTowardHand

        try recorder.start(writingTo: url, preferHighRate: true)
        let analyzer = LiveMotionAnalyzer(sampleRate: recorder.sampleRate, crownTowardHand: crownTowardHand)
        self.analyzer = analyzer

        // 采集线程：逐帧实时分析；每 ~0.1 s 把快照推到主线程刷新界面
        let uiEvery = max(1, Int(recorder.sampleRate / 10))
        let waveEvery = max(1, Int(recorder.sampleRate / 50))
        var counter = 0
        var pendingWave: [(Double, Double, Double)] = []
        var meter = RateMeter()
        let recordingID = sessionID
        let resetFlag = manualSetResetFlag
        recorder.onSample = { [weak self] s in
            LiveLinkSender.shared.offer(s)
            if resetFlag.consume() {
                analyzer.endCurrentSet()
            }
            let counted = analyzer.process(s)
            meter.tick(s.t)
            LiveStreamer.shared.offer(mode: "workout", sample: s, rate: meter.rate, snapshot: analyzer.snapshot)
            counter += 1
            if counter % waveEvery == 0 {
                pendingWave.append((s.userAcceleration.length, s.rotationRate.length * 180 / .pi, analyzer.snapshot.currentVelocity))
            }
            if counter % uiEvery == 0 || counted {
                let snap = analyzer.snapshot
                let wave = pendingWave
                pendingWave.removeAll(keepingCapacity: true)
                DispatchQueue.main.async {
                    guard let self, self.sessionID == recordingID, self.phase == .running || self.phase == .paused else { return }
                    self.live = snap
                    for w in wave { self.waveform.append(acc: w.0, gyro: w.1, vel: w.2) }
                    let update = self.restTracker.ingest(snapshot: snap, at: Date())
                    self.syncRestTrackerState()
                    self.applyRestTrackerUpdate(update)
                }
            }
        }
    }

    private var lastCrownTowardHand = true

    /// 查询一段时间内的总步数与计步距离；不可用或失败时返回 nil。
    private static func pedometerTotals(_ pedometer: CMPedometer, from start: Date,
                                        to end: Date) async -> (steps: Int, meters: Double?)? {
        guard CMPedometer.isStepCountingAvailable(), end > start else { return nil }
        return await withCheckedContinuation { continuation in
            pedometer.queryPedometerData(from: start, to: end) { data, _ in
                continuation.resume(returning: data.map { ($0.numberOfSteps.intValue, $0.distance?.doubleValue) })
            }
        }
    }

    private func startPedometer(from date: Date) {
        guard kind == .route else { return }
        routeSegments.begin(at: date)
        guard CMPedometer.isStepCountingAvailable() else { return }
        let recordingID = sessionID
        pedometer.startUpdates(from: date) { [weak self] data, _ in
            guard let data else { return }
            DispatchQueue.main.async {
                guard let self, self.sessionID == recordingID, self.phase == .running else { return }
                guard self.routeSegments.receive(steps: data.numberOfSteps.intValue,
                                                 meters: data.distance?.doubleValue, since: date) else { return }
                self.steps = self.routeSegments.liveSteps
                self.pedometerDistance = self.routeSegments.liveMeters
                if let c = data.currentCadence?.doubleValue { self.cadence = c * 60 }
                let stats = self.currentStats
                LiveStreamer.shared.updateContext(steps: stats.steps, distance: stats.distance, heartRate: self.heartRate)
            }
        }
    }

    private func stopPedometer(at date: Date) {
        guard kind == .route else { return }
        pedometer.stopUpdates()
        routeSegments.close(at: date)
        cadence = 0
    }

    // MARK: 收尾

    private func finish(at endDate: Date) async {
        endedAt = endDate
        ticker?.invalidate(); ticker = nil
        LiveStreamer.shared.sendInterval = 0.1
        if kind == .motion {
            recorder.onSample = nil
            recorder.stop()
            analyzer?.finish()
            if let snap = analyzer?.snapshot {
                live = snap
                restTracker.observeFinalRepCount(snap.repCount)
            }
            if let finalReps = restTracker.finish() {
                setRepsHistory.append(finalReps)
            }
            isInRest = false
            restStartDate = nil
            displayedRepsInSet = 0
            completedSetsCount = setRepsHistory.count
        }
        tracker?.stop()
        stopPedometer(at: endDate)

        var workout: HKWorkout?
        if let builder {
            do {
                try await builder.endCollection(at: endDate)
                workout = try await builder.finishWorkout()
            } catch {
                // 结果未知时不重建训练，继续保留本地摘要。
                workout = nil
            }
        }
        await tracker?.attach(to: workout)
        let routeSummary = RouteAnalyzer.summarize(routePoints)
        if kind == .route, let startDate {
            routeDistance = routeSegments.gpsDistance(routePoints, from: startDate)
            var finalSteps = 0
            var finalMeters = 0.0
            for segment in routeSegments.finished {
                let exact = await Self.pedometerTotals(pedometer, from: segment.interval.start, to: segment.interval.end)
                let reading = segment.resolved(with: exact)
                finalSteps += reading.steps
                finalMeters += reading.meters
            }
            steps = finalSteps
            pedometerDistance = finalMeters
        }

        // 健身：200 Hz 原始文件降到 15 Hz 再压缩传给 iPhone（流式处理，放到后台避免卡住界面）
        var packed: (data: Data, count: Int)?
        if kind == .motion, let raw = rawURL {
            let expectedCount = recorder.sampleCount
            packed = await Task.detached(priority: .utility) { () -> (Data, Int)? in
                guard let result = try? MotionDownsampler.downsampleFile(at: raw),
                      result.sourceCount == expectedCount, result.count > 0,
                      let zipped = try? MotionSampleCodec.compress(result.data) else { return nil }
                return (zipped, result.count)
            }.value
        }

        var totals = currentStats
        if kind == .route {
            let finalHealth = workout?.statistics(for: HKQuantityType(.distanceWalkingRunning))?
                .sumQuantity()?.doubleValue(for: .meter())
            totals.distance = Self.preferredDistance(health: healthDistance, route: routeDistance,
                                                     pedometer: pedometerDistance, finalHealth: finalHealth)
        }
        var meta = SessionMeta(
            id: sessionID,
            startDate: startDate ?? endDate, endDate: endDate,
            sampleRate: kind == .motion ? (packed != nil ? LiveLink.fileRate : recorder.sampleRate) : 0,
            sampleCount: kind == .motion ? (packed?.count ?? recorder.sampleCount) : routePoints.count,
            activityName: modeTitle, steps: totals.steps,
            distanceMeters: totals.distance,
            activeEnergyKcal: activeEnergy,
            averageHeartRate: heartRates.isEmpty ? nil : heartRates.reduce(0, +) / Double(heartRates.count),
            maxHeartRate: heartRates.max(),
            liveRepCount: totals.reps, crownTowardHand: lastCrownTowardHand,
            isHighRate: kind == .motion && recorder.isHighRate, kind: kind
        )
        if kind == .motion {
            meta.captureRate = recorder.sampleRate
            meta.setCount = totals.sets
        }
        meta.activeDuration = elapsed(at: endDate)
        lastMeta = meta
        let newRecap = WorkoutRecap(
            kind: kind, title: modeTitle, duration: max(0, meta.activeDuration ?? meta.duration),
            setReps: setRepsHistory, totalReps: totals.reps,
            distanceMeters: meta.distanceMeters,
            splitPaces: WorkoutRecap.splitPaces(from: routeSummary.splits),
            averagePace: routeSummary.averagePace,
            averageHeartRate: meta.averageHeartRate,
            heartSeries: WorkoutRecap.heartSeries(from: heartRates),
            targetMeters: kind == .route ? runTargetMeters : nil,
            goalReached: kind == .route && goalReached)
        recap = newRecap

        let historyItem = WatchWorkoutHistoryItem(id: sessionID, finishedAt: endDate, recap: newRecap)
        let store = historyStore
        let historySaveResult: Result<[WatchWorkoutHistoryItem], Error> = await Task.detached(priority: .utility) {
            Result { try store.append(historyItem) }
        }.value
        let historySaved: Bool
        switch historySaveResult {
        case .success(let items):
            historySaved = true
            recentHistory = items
            historyStoreDamaged = false
        case .failure(let error):
            historySaved = false
            if let storeError = error as? HistoryStoreError, storeError == .damagedStore {
                historyStoreDamaged = true
            }
            print("[LS-HISTORY] 保存本地历史失败")
        }
        LiveLinkSender.shared.end(meta: meta)
        let finalMeta = meta
        let points = routePoints
        let motion = packed?.data
        let staged = await Task.detached(priority: .utility) { () -> URL? in
            let data = finalMeta.resolvedKind == .motion ? motion : try? JSONEncoder().encode(points)
            guard let data else { return nil }
            return try? WatchTransferFiles.stage(data, meta: finalMeta, in: PhoneConnector.outbox)
        }.value
        PhoneConnector.shared.activeRaw = nil
        if let staged { PhoneConnector.shared.transfer(dataURL: staged, meta: meta) }
        tracker = nil
        rawURL = nil

        let result = WorkoutSaveResult(healthConfirmed: workout != nil, historySaved: historySaved, transferStaged: staged != nil)
        saveResult = result
        if result.complete { WKInterfaceDevice.current().play(.success) }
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
            guard self.session === workoutSession else { return }
            if self.phase == .starting, toState == .ended {
                self.errorMessage = "训练在启动时中断，请重试。"
                return
            }
            guard self.phase == .running || self.phase == .paused || self.phase == .finishing else { return }
            if self.phase == .finishing && toState != .ended { return }
            switch toState {
            case .running:
                self.recorder.setPaused(false)
                self.tracker?.setPaused(false, at: date)
                if self.phase == .paused {
                    self.phase = .running
                    self.startPedometer(from: date)
                    if let at = self.pausedAt { self.pausedAccum += date.timeIntervalSince(at); self.pausedAt = nil }
                    self.restTracker.setPaused(false, at: date)
                }
            case .paused:
                self.recorder.setPaused(true)
                self.tracker?.setPaused(true, at: date)
                self.stopPedometer(at: date)
                self.phase = .paused
                if self.pausedAt == nil { self.pausedAt = date }
                self.restTracker.setPaused(true, at: date)
            case .ended:
                guard self.finishGate.begin(callback: workoutSession, current: self.session) else { return }
                self.phase = .finishing
                self.recorder.setPaused(true)
                self.tracker?.setPaused(true, at: date)
                await self.finish(at: date)
            default: break
            }
        }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        Task { @MainActor in
            guard self.session === workoutSession else { return }
            self.errorMessage = Self.startErrorText(error)
            // 训练进行中会话失败：结束并保存已有数据，不能让界面停在一个已失效的训练上
            if self.phase == .running || self.phase == .paused { self.end() }
        }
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
            guard self.builder === workoutBuilder else { return }
            if let hr { self.heartRate = hr; self.heartRates.append(hr) }
            if let energy { self.activeEnergy = energy }
            if let dist { self.healthDistance = dist }
            let stats = self.currentStats
            LiveStreamer.shared.updateContext(steps: stats.steps, distance: stats.distance, heartRate: self.heartRate)
        }
    }
}
