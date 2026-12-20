import Foundation
import TrainingCore
#if canImport(WatchConnectivity)
import WatchConnectivity
#endif
#if canImport(HealthKit)
import HealthKit
#endif

// MARK: - Sendable Transport & Launcher Abstractions

/// 由底层 `WCSessionDelegate` 同步解析后的 `Sendable` 跨端事件（避免非 Sendable `[String: Any]` 跨并发域）。
enum WatchLiveLinkIncoming: Sendable, Equatable {
    case event(WatchLiveLink.Event)
    case motionChunk(WatchLiveLink.Chunk)
    case livePacket(WatchLivePacket)
    case sessionFile(kind: WatchSessionKind, meta: WatchSessionMeta, fileURL: URL)
    /// 向后兼容旧版 `lymmaEvent` 队列消息，确保同一 App 内仅注册唯一一个 `WCSessionDelegate`。
    case legacyEventData(Data)
}

/// 可注入测试替身的 LiveLink v1 传输端口。
protocol WatchLiveLinkTransport: Sendable {
    var connectionState: WatchConnectionState { get }
    func setHandlers(
        onStateChange: @escaping @Sendable (WatchConnectionState) -> Void,
        onIncoming: @escaping @Sendable (WatchLiveLinkIncoming) -> Void
    )
    func activate()
    func sendCommand(_ command: WatchLiveLink.Command, session: UUID?) async -> WatchLiveLink.WatchStatus?
    func updateRunTarget(meters: Double) throws(TrainingFailure)
}

/// 可注入测试替身的 HealthKit 手表冷启动端口（封装 `HKHealthStore.startWatchApp`）。
protocol WatchWorkoutLauncher: Sendable {
    func startWatchWorkout(_ kind: WatchWorkoutLaunchKind) async throws(TrainingFailure)
}

// MARK: - WatchLiveLinkAdapter (Phone-Side Receiver, Live Analyzer & Coordinator)

/// iPhone 端 Watch LiveLink v1 完整接收与控制适配器（对齐 `apps/watchos/docs/watch-api/README.md`）：
/// 1. 接收手表实时消息（`lsStart`、`LSC1` 15 Hz 动作块、`lsStat`、`lsRoute`、`lsEnd`、`live` 调试包）；
/// 2. 接收训练结束后 `transferFile` 权威文件（`.lsms` / `.lsroute`）并通过 `WatchSessionStore` 幂等覆盖临时版；
/// 3. 将跑步里程自动幂等同步至 `LocalJournal`，并将手表会话汇总提供给 `AchievementEngine`；
/// 4. 在用户明确设置佩戴侧后，将实时腕部姿态桥接至 `VisionPhoneCounter`（驱动 4 大哑铃腕部纠偏规则）；
/// 5. 支持远程唤起手表训练（`HKHealthStore.startWatchApp`）、远程控制（`lsCmd`）及下发跑步目标距离（`lsRunTarget`）；
/// 6. 同一 `WCSessionDelegate` 兼容透传旧版 `"lymmaEvent"` 消息至 `JournalSyncAdapter`。
actor WatchLiveLinkAdapter: PhoneWatchBridge {
    private struct ActiveLiveState {
        var id: UUID
        var kind: WatchSessionKind
        var title: String
        var startDate: Date
        var sampleRate: Double
        var crownTowardHand: Bool
        var awaitingStart = false
        var ended: Bool = false
        var endMeta: WatchSessionMeta?
        var stats: WatchLiveLink.Stats = WatchLiveLink.Stats()
        var hasStats = false
        var samples: [WatchMotionSample] = []
        var routePoints: [WatchRoutePoint] = []
        var routeSummary: WatchRouteSummary = WatchRouteSummary()
        var currentPace: Double = 0
        var receivedChunks: Int = 0
        var missingChunks: Int = 0
        var receivedSequences = Set<UInt32>()
        var lastSeq: UInt32?
        var lastDataAt: Date?
        var recentElevation: [Double] = []
        var recentGyro: [Double] = []
        var decimator: Int = 0
        var latestReport: WatchSessionReport?
        var latestDebugPacket: WatchLivePacket?
        var neutralWristPose: WatchWristPose?

        mutating func finish(with meta: WatchSessionMeta) {
            ended = true
            endMeta = meta
            kind = meta.resolvedKind
            startDate = meta.startDate
            title = meta.activityName
            sampleRate = meta.sampleRate
            crownTowardHand = meta.crownTowardHand
            stats.elapsed = meta.trainingDuration
            stats.steps = kind == .route ? max(0, meta.steps) : 0
            stats.distance = kind == .route ? (meta.distanceMeters > 0 ? meta.distanceMeters : routeSummary.distance) : 0
            stats.energy = meta.activeEnergyKcal
            stats.reps = meta.liveRepCount
            if let sets = meta.setCount { stats.sets = sets }
            stats.inSet = false
        }
    }

    private let transport: any WatchLiveLinkTransport
    private let launcher: any WatchWorkoutLauncher
    private let store: WatchSessionStore
    private let now: @Sendable () -> Date
    private let minimumLiveAnalysisInterval: TimeInterval
    private let sessionIssued: Date
    private var closed = false

    private weak var attachedJournal: LocalJournal?
    private weak var attachedCounter: VisionPhoneCounter?
    private weak var attachedLegacyConnectivity: JournalSyncAdapter?

    /// 用户明确配置的腕表佩戴侧；未知时为 `nil`，绝不猜测（遵循 `docs/architecture.md`）。
    private var watchWristSide: WorkingSide?
    private var currentConnectionState: WatchConnectionState
    private var liveState: ActiveLiveState?
    private var retiredSessions: [UUID] = []
    private var receiveTask: Task<Void, Never>?

    private func retire(_ id: UUID) {
        guard !retiredSessions.contains(id) else { return }
        retiredSessions.append(id)
        if retiredSessions.count > 64 { retiredSessions.removeFirst() }
    }

    deinit { receiveTask?.cancel() }

    private var latestDebugPacketStandalone: WatchLivePacket?

    private var liveAnalyzing = false
    private var pendingLiveAnalysis = false
    private var lastLiveAnalysisAt: Date = .distantPast
    private var lastLiveAnalysisCost: TimeInterval = 0

    private var connectionContinuations: [UUID: AsyncStream<WatchConnectionState>.Continuation] = [:]
    private var liveContinuations: [UUID: AsyncStream<WatchLiveSessionSnapshot?>.Continuation] = [:]
    private var storedContinuations: [UUID: AsyncStream<[WatchStoredSessionSummary]>.Continuation] = [:]
    private var wristContinuations: [UUID: AsyncStream<WristPoseSample>.Continuation] = [:]

    init(
        transport: any WatchLiveLinkTransport,
        launcher: any WatchWorkoutLauncher,
        store: WatchSessionStore = WatchSessionStore(),
        now: @escaping @Sendable () -> Date = { .now },
        minimumLiveAnalysisInterval: TimeInterval = 1.5,
        sessionIssued: Date = .distantPast
    ) {
        self.transport = transport
        self.launcher = launcher
        self.store = store
        self.now = now
        self.minimumLiveAnalysisInterval = minimumLiveAnalysisInterval
        self.sessionIssued = sessionIssued
        self.currentConnectionState = transport.connectionState
    }

    #if canImport(WatchConnectivity) && canImport(HealthKit) && os(iOS)
    init(
        store: WatchSessionStore = WatchSessionStore(),
        now: @escaping @Sendable () -> Date = { .now }
    ) {
        let systemTransport = SystemWatchLiveLinkTransport()
        self.transport = systemTransport
        self.launcher = SystemWatchWorkoutLauncher()
        self.store = store
        self.now = now
        self.minimumLiveAnalysisInterval = 1.5
        self.sessionIssued = .distantPast
        self.currentConnectionState = systemTransport.connectionState
    }
    #endif

    // MARK: - Wiring & Configuration

    func attachJournal(_ journal: LocalJournal?) {
        attachedJournal = journal
    }

    func attachCounter(_ counter: VisionPhoneCounter?) {
        attachedCounter = counter
    }

    func attachLegacyConnectivity(_ adapter: JournalSyncAdapter?) {
        attachedLegacyConnectivity = adapter
    }

    /// 显式设置用户佩戴 Apple Watch 的手臂侧；设为 `nil` 则停止向相机引擎注入腕部样本。
    func setWatchWristSide(_ side: WorkingSide?) {
        watchWristSide = side
        if side == nil, let counter = attachedCounter {
            Task { await counter.clearLiveWristSample() }
        }
    }

    /// 开始新一组或重新校准时重置中立腕姿基线。
    func resetWristNeutralBaseline() {
        liveState?.neutralWristPose = nil
    }

    // MARK: - PhoneWatchBridge

    func activate() async {
        guard !closed, receiveTask == nil else { return }
        // 系统回调按入队顺序处理，避免每个数据块各启一个任务导致乱序覆盖。
        let (stream, continuation) = AsyncStream<WatchLiveLinkIncoming>.makeStream()
        receiveTask = Task { [weak self] in
            for await event in stream {
                guard let self, !Task.isCancelled else { break }
                await self.receive(event)
            }
        }
        transport.setHandlers(
            onStateChange: { [weak self] state in
                Task { await self?.handleConnectionState(state) }
            },
            onIncoming: { incoming in
                continuation.yield(incoming)
            }
        )
        transport.activate()
        handleConnectionState(transport.connectionState)
        await broadcastStoredSessions()
    }

    func shutdown() {
        closed = true
        transport.setHandlers(onStateChange: { _ in }, onIncoming: { _ in })
        receiveTask?.cancel()
        liveState = nil
        for observer in connectionContinuations.values { observer.finish() }
        for observer in liveContinuations.values { observer.finish() }
        for observer in storedContinuations.values { observer.finish() }
        for observer in wristContinuations.values { observer.finish() }
    }

    func connectionStates() async -> AsyncStream<WatchConnectionState> {
        let token = UUID()
        let (stream, cont) = AsyncStream<WatchConnectionState>.makeStream(bufferingPolicy: .bufferingNewest(1))
        connectionContinuations[token] = cont
        cont.yield(currentConnectionState)
        cont.onTermination = { [weak self] _ in
            Task { await self?.removeConnectionSubscriber(token) }
        }
        return stream
    }

    /// 用户手动检查时读系统实况，避免在激活或安装通知送达前沿用上一次的状态。
    func refreshConnectionState() -> WatchConnectionState {
        guard !closed else { return .disconnected }
        let state = transport.connectionState
        if state != currentConnectionState { handleConnectionState(state) }
        return state
    }

    func liveSessionSnapshots() async -> AsyncStream<WatchLiveSessionSnapshot?> {
        let token = UUID()
        let (stream, cont) = AsyncStream<WatchLiveSessionSnapshot?>.makeStream(bufferingPolicy: .bufferingNewest(1))
        liveContinuations[token] = cont
        cont.yield(makeLiveSnapshot())
        cont.onTermination = { [weak self] _ in
            Task { await self?.removeLiveSubscriber(token) }
        }
        return stream
    }

    func storedSessions() async -> AsyncStream<[WatchStoredSessionSummary]> {
        let token = UUID()
        let (stream, cont) = AsyncStream<[WatchStoredSessionSummary]>.makeStream(bufferingPolicy: .bufferingNewest(1))
        storedContinuations[token] = cont
        let items = (try? await store.listDisplaySummaries()) ?? []
        cont.yield(items)
        cont.onTermination = { [weak self] _ in
            Task { await self?.removeStoredSubscriber(token) }
        }
        return stream
    }

    /// 订阅经手表实时流转换出的 `WristPoseSample`（需先设置 `setWatchWristSide`）。
    func liveWristSamples() -> AsyncStream<WristPoseSample> {
        let token = UUID()
        let (stream, cont) = AsyncStream<WristPoseSample>.makeStream(bufferingPolicy: .bufferingNewest(4))
        wristContinuations[token] = cont
        cont.onTermination = { [weak self] _ in
            Task { await self?.removeWristSubscriber(token) }
        }
        return stream
    }

    func launchWatchWorkout(_ kind: WatchWorkoutLaunchKind) async throws(TrainingFailure) {
        try await launcher.startWatchWorkout(kind)
    }

    func sendCommand(_ command: WatchLiveLink.Command, session: UUID? = nil) async -> WatchLiveLink.WatchStatus? {
        guard !closed, !Task.isCancelled, command != .end || session != nil else { return nil }
        return await transport.sendCommand(command, session: session)
    }

    func setRunTarget(meters: Double) async throws(TrainingFailure) {
        guard meters.isFinite, meters >= 0, meters <= WatchLiveLink.maxRunTargetMeters else {
            throw .invalidInput
        }
        try transport.updateRunTarget(meters: meters)
    }

    func loadReport(sessionID: UUID) async throws(TrainingFailure) -> WatchSessionReport? {
        try await store.loadReport(sessionID: sessionID)
    }

    func loadRoute(sessionID: UUID) async throws(TrainingFailure) -> [WatchRoutePoint] {
        try await store.loadRoute(sessionID: sessionID)
    }

    func loadSamples(sessionID: UUID) async throws(TrainingFailure) -> [WatchMotionSample] {
        try await store.loadSamples(sessionID: sessionID)
    }

    func deleteSession(sessionID: UUID) async throws(TrainingFailure) {
        try await store.deleteSession(sessionID: sessionID)
        await broadcastStoredSessions()
    }

    func dismissEndedLiveSession() async {
        guard let state = liveState, state.ended else { return }
        retire(state.id)
        liveState = nil
        broadcastLiveSnapshot()
    }

    /// 导出全部已保存 Watch 训练的成就会话样本（供 `LocalAchievementStore` 合并去重）。
    func achievementWorkoutSamples() async throws(TrainingFailure) -> [AchievementWorkoutSample] {
        try await store.achievementWorkoutSamples()
    }

    func latestDebugPacket() -> WatchLivePacket? {
        liveState?.latestDebugPacket ?? latestDebugPacketStandalone
    }

    // MARK: - Incoming Message & File Pipeline

    func receive(_ incoming: WatchLiveLinkIncoming) async {
        guard !closed else { return }
        switch incoming {
        case .event(let event):
            await handleEvent(event)
        case .motionChunk(let chunk):
            await handleMotionChunk(chunk)
        case .livePacket(let packet):
            await handleLivePacket(packet)
        case .sessionFile(let kind, let meta, let fileURL):
            await handleFinalFile(kind: kind, meta: meta, fileURL: fileURL)
        case .legacyEventData(let data):
            if let legacy = attachedLegacyConnectivity {
                _ = try? await legacy.receiveIncomingEventData(data)
            }
        }
    }

    private func handleEvent(_ event: WatchLiveLink.Event) async {
        let timestamp = now()
        switch event {
        case .start(let start):
            guard start.startDate >= sessionIssued, !retiredSessions.contains(start.id), start.sampleRate.isFinite,
                  (0...1000).contains(start.sampleRate) else { return }
            if var existing = liveState, existing.id == start.id {
                // `lsStart` 可能因即时发送失败 + transferUserInfo 补发而到达两次，或晚于首个数据块到达：补全元数据即可
                guard existing.awaitingStart && !existing.ended else { return }
                existing.awaitingStart = false
                existing.kind = start.kind
                existing.title = start.title
                existing.startDate = start.startDate
                existing.sampleRate = start.sampleRate
                existing.crownTowardHand = start.crownTowardHand
                liveState = existing
            } else {
                if let active = liveState {
                    guard start.startDate >= active.startDate else { return }
                    retire(active.id)
                    if !active.ended { await finalizeProvisionalIfNeeded() }
                }
                liveState = ActiveLiveState(
                    id: start.id,
                    kind: start.kind,
                    title: start.title,
                    startDate: start.startDate,
                    sampleRate: start.sampleRate,
                    crownTowardHand: start.crownTowardHand,
                    lastDataAt: timestamp
                )
            }
            broadcastLiveSnapshot()

        case .stats(let id, let stats):
            guard !retiredSessions.contains(id), stats.elapsed.isFinite, stats.elapsed >= 0 else { return }
            if liveState?.id != id {
                await beginImplicitSession(id: id, firstOffsetSeconds: stats.elapsed, kind: .motion, at: timestamp)
            }
            guard var state = liveState, state.id == id, !state.ended, stats.elapsed >= state.stats.elapsed,
                  !state.hasStats || stats != state.stats else { return }
            state.stats = stats
            state.hasStats = true
            state.lastDataAt = timestamp
            liveState = state
            broadcastLiveSnapshot()

        case .route(let id, let points):
            guard !retiredSessions.contains(id) else { return }
            if liveState?.id != id {
                await beginImplicitSession(id: id, firstOffsetSeconds: points.first?.t ?? 0, kind: .route, at: timestamp)
            }
            guard var state = liveState, state.id == id, !state.ended else { return }
            // lsStat 没有运动类型。首个路线包可以纠正隐式会话，无需等到补发 lsStart。
            if state.awaitingStart && state.samples.isEmpty && state.kind == .motion {
                state.kind = .route
                state.title = "跑步"
                state.sampleRate = 0
            }
            guard state.kind == .route else { return }
            let lastOffset = state.routePoints.last?.t ?? -.infinity
            state.routePoints.append(contentsOf: points)
            state.routePoints = WatchRouteAnalyzer.deduplicatedValid(state.routePoints)
            state.routeSummary = WatchRouteAnalyzer.summarize(state.routePoints)
            state.currentPace = WatchRouteAnalyzer.recentPace(state.routePoints)
            if let offset = state.routePoints.last?.t, offset > lastOffset {
                state.lastDataAt = timestamp
            }
            liveState = state
            broadcastLiveSnapshot()

        case .end(let meta):
            if meta.isDemo || meta.startDate < sessionIssued {
                retire(meta.id)
                if liveState?.id == meta.id {
                    liveState = nil
                    broadcastLiveSnapshot()
                }
                return
            }
            guard meta.endDate >= meta.startDate, meta.sampleCount >= 0,
                  (0...1000).contains(meta.sampleRate) else { return }
            let matching = liveState?.id == meta.id ? liveState : nil
            if var state = matching, !state.ended {
                state.finish(with: meta)
                state.lastDataAt = timestamp
                liveState = state
                broadcastLiveSnapshot()
            }
            // 结束摘要独立于实时流；旧场次补发只入自己的记录，不接管当前训练。
            retire(meta.id)
            if (try? await store.saveEndSummary(meta: meta, samples: matching?.samples ?? [],
                                                points: matching?.routePoints ?? [], journal: attachedJournal)) != nil {
                await broadcastStoredSessions()
            }
        }
    }

    private func handleMotionChunk(_ chunk: WatchLiveLink.Chunk) async {
        let timestamp = now()
        guard !retiredSessions.contains(chunk.session), !chunk.samples.isEmpty else { return }
        if liveState?.id != chunk.session {
            await beginImplicitSession(
                id: chunk.session,
                firstOffsetSeconds: chunk.samples.first?.t ?? 0,
                kind: .motion,
                at: timestamp
            )
        }
        guard var state = liveState, state.id == chunk.session, !state.ended,
              state.receivedSequences.insert(chunk.seq).inserted else { return }
        let highest = max(state.lastSeq ?? chunk.seq, chunk.seq)
        state.lastSeq = highest
        state.receivedChunks = state.receivedSequences.count
        // LiveLink 从 0 开始，先转成 Int 避免序号上限处溢出。
        state.missingChunks = Int(highest) + 1 - state.receivedChunks
        let lastOffset = state.samples.last?.t ?? -Double.infinity
        if let offset = chunk.samples.last?.t, offset > lastOffset { state.lastDataAt = timestamp }
        let outOfOrder = lastOffset > (chunk.samples.first?.t ?? 0)
        state.samples.append(contentsOf: chunk.samples)
        if outOfOrder {
            state.samples.sort { $0.t < $1.t }
            // 补包只补历史。旧腕姿不能刷新实时纠偏的新鲜度。
            liveState = state
            broadcastLiveSnapshot()
            scheduleLiveAnalysis()
            return
        }
        if state.sampleRate <= 0 {
            state.sampleRate = WatchLiveLink.streamRate
        }

        // 维护最近 10 秒前臂抬角与角速度曲线（不超过 20 Hz）
        let every = max(1, Int((state.sampleRate / 20.0).rounded(.down)))
        let keep = max(20, Int((state.sampleRate / Double(every) * 10.0).rounded()))
        for sample in chunk.samples {
            state.decimator += 1
            guard state.decimator % every == 0 else { continue }
            let pose = WatchWristKinematics.pose(sample, crownTowardHand: state.crownTowardHand)
            state.recentElevation.append(pose.elevation)
            state.recentGyro.append(sample.rotationRate.length * 180.0 / .pi)
        }
        if state.recentElevation.count > keep {
            state.recentElevation.removeFirst(state.recentElevation.count - keep)
            state.recentGyro.removeFirst(state.recentGyro.count - keep)
        }

        // 将最新一帧腕部姿态桥接至相机姿态引擎（仅当佩戴侧明确已知时）
        if let latestSample = chunk.samples.last {
            let currentPose = WatchWristKinematics.pose(latestSample, crownTowardHand: state.crownTowardHand)
            if state.neutralWristPose == nil {
                state.neutralWristPose = currentPose
            }
            if let side = watchWristSide, let baseline = state.neutralWristPose {
                let speedMPS: Double? = {
                    guard let pkt = state.latestDebugPacket, pkt.mode == "workout", pkt.velocity > 0 else {
                        return nil
                    }
                    return pkt.velocity
                }()
                let wristSample = WatchWristKinematics.makeWristMotionSample(
                    side: side,
                    baseline: baseline,
                    current: currentPose,
                    concentricVelocityMPS: speedMPS
                )
                await emitLiveWristSample(wristSample, at: timestamp)
            }
        }

        liveState = state
        broadcastLiveSnapshot()
        scheduleLiveAnalysis()
    }

    private func handleLivePacket(_ packet: WatchLivePacket) async {
        let timestamp = now()
        latestDebugPacketStandalone = packet
        if var state = liveState, !state.ended {
            // 调试摘要无会话 ID，不作为断联收尾的计时依据。
            state.latestDebugPacket = packet
            if packet.mode == "workout", let side = watchWristSide {
                let currentPose = WatchWristPose(elevation: packet.elevation, roll: packet.wristRoll, heading: packet.attitude.yaw)
                if state.neutralWristPose == nil {
                    state.neutralWristPose = currentPose
                }
                if let baseline = state.neutralWristPose {
                    let wristSample = WatchWristKinematics.makeWristMotionSample(
                        side: side,
                        baseline: baseline,
                        current: currentPose,
                        concentricVelocityMPS: packet.velocity > 0 ? packet.velocity : nil
                    )
                    await emitLiveWristSample(wristSample, at: timestamp)
                }
            }
            liveState = state
            broadcastLiveSnapshot()
        }
    }

    private func handleFinalFile(
        kind: WatchSessionKind,
        meta: WatchSessionMeta,
        fileURL: URL
    ) async {
        do {
            // 旧登录期间开始的训练仅可补全本账号已保存的记录。
            if meta.startDate < sessionIssued {
                guard try await store.summary(for: meta.id) != nil, !closed else { return }
            }
            _ = try await store.ingestFinalFile(
                at: fileURL,
                kind: kind,
                meta: meta,
                journal: attachedJournal
            )
            retire(meta.id)
            // 如果当前仍停留在刚结束的同一会话，更新最终报告
            if var state = liveState, state.id == meta.id {
                state.latestReport = try? await store.loadReport(sessionID: meta.id)
                if kind == .route {
                    let finalRoute = (try? await store.loadRoute(sessionID: meta.id)) ?? state.routePoints
                    state.routePoints = finalRoute
                    state.routeSummary = WatchRouteAnalyzer.summarize(finalRoute)
                }
                if liveState?.id == meta.id, !closed {
                    state.finish(with: meta)
                    liveState = state
                    broadcastLiveSnapshot()
                }
            }
            await broadcastStoredSessions()
        } catch {
            // 保持原状态不崩溃；损坏文件留待用户诊断处理
        }
    }

    // MARK: - Live Analysis & Provisional Save

    private func beginImplicitSession(
        id: UUID,
        firstOffsetSeconds: Double,
        kind: WatchSessionKind,
        at timestamp: Date
    ) async {
        let startDate = timestamp.addingTimeInterval(-max(0, firstOffsetSeconds))
        guard startDate >= sessionIssued else { return }
        if let active = liveState {
            // 进行中换会话需要明确的 lsStart，迟到的其他会话包不能抢占。
            guard active.ended else { return }
            retire(active.id)
        }
        liveState = ActiveLiveState(
            id: id,
            kind: kind,
            title: kind == .route ? "跑步" : "训练",
            startDate: startDate,
            sampleRate: kind == .motion ? WatchLiveLink.streamRate : 0,
            crownTowardHand: true,
            awaitingStart: true,
            lastDataAt: timestamp
        )
    }

    private func scheduleLiveAnalysis() {
        guard let state = liveState, !state.ended, state.kind == .motion, state.samples.count > 50 else { return }
        if liveAnalyzing {
            pendingLiveAnalysis = true
            return
        }
        let throttle = max(minimumLiveAnalysisInterval, lastLiveAnalysisCost * 4.0)
        let elapsedSinceLast = now().timeIntervalSince(lastLiveAnalysisAt)
        if elapsedSinceLast < throttle {
            pendingLiveAnalysis = true
            return
        }
        runLiveAnalysis()
    }

    private func runLiveAnalysis() {
        guard let state = liveState, !state.ended, state.kind == .motion, state.samples.count > 50 else { return }
        liveAnalyzing = true
        pendingLiveAnalysis = false
        lastLiveAnalysisAt = now()

        let sessionID = state.id
        let samplesSnapshot = state.samples
        let meta = buildProvisionalMeta(from: state)
        let startedAt = Date()

        Task { [weak self] in
            let report = await Task.detached(priority: .userInitiated) {
                WatchSessionAnalyzer.analyze(samples: samplesSnapshot, meta: meta)
            }.value
            let cost = Date().timeIntervalSince(startedAt)
            await self?.finishLiveAnalysis(sessionID: sessionID, report: report, cost: cost)
        }
    }

    private func finishLiveAnalysis(sessionID: UUID, report: WatchSessionReport, cost: TimeInterval) {
        if var state = liveState, state.id == sessionID, !state.ended {
            state.latestReport = report
            liveState = state
            broadcastLiveSnapshot()
        }
        lastLiveAnalysisCost = cost
        liveAnalyzing = false
        if pendingLiveAnalysis {
            scheduleLiveAnalysis()
        }
    }

    private func finalizeProvisionalIfNeeded() async {
        guard let state = liveState, !state.ended else { return }
        var meta = buildProvisionalMeta(from: state)
        switch state.kind {
        case .motion:
            guard state.samples.count > 20 else { return }
            // lsStat 的次数已含当前组，组数只含已完成组。仅在断联收尾时补这一组。
            let completed = state.stats.sets
            if state.stats.inSet, completed >= 0, completed < meta.liveRepCount {
                meta.setCount = completed + 1
            }
            _ = try? await store.saveProvisionalMotion(
                meta: meta,
                samples: state.samples,
                journal: attachedJournal
            )
            await broadcastStoredSessions()
        case .route:
            guard !state.routePoints.isEmpty || meta.distanceMeters > 0 || meta.steps > 0 else { return }
            _ = try? await store.saveProvisionalRoute(
                meta: meta,
                points: state.routePoints,
                journal: attachedJournal
            )
            await broadcastStoredSessions()
        }
    }

    private func buildProvisionalMeta(from state: ActiveLiveState) -> WatchSessionMeta {
        let fs = state.samples.count > 10
            ? WatchSessionAnalyzer.estimateSampleRate(state.samples, fallback: state.sampleRate)
            : state.sampleRate
        // 没收到结束消息时，等下一场开始才收尾；结束时间取最后一次收到数据，不用收尾时刻。
        let lastData = max(state.startDate, state.lastDataAt ?? state.startDate)
        let distance = state.stats.distance.isFinite && state.stats.distance > 0
            ? state.stats.distance : state.routeSummary.distance
        let reps = state.kind == .motion && state.hasStats ? max(0, state.stats.reps) : 0
        return WatchSessionMeta(
            id: state.id,
            startDate: state.startDate,
            endDate: lastData,
            sampleRate: state.kind == .motion ? fs : 0,
            sampleCount: state.kind == .motion ? state.samples.count : state.routePoints.count,
            activityName: state.title,
            steps: state.kind == .route ? max(0, state.stats.steps) : 0,
            distanceMeters: state.kind == .route ? distance : 0,
            activeEnergyKcal: state.stats.energy,
            averageHeartRate: state.stats.heartRate > 0 ? state.stats.heartRate : nil,
            maxHeartRate: state.stats.heartRate > 0 ? state.stats.heartRate : nil,
            liveRepCount: reps,
            crownTowardHand: state.crownTowardHand,
            isHighRate: fs > 150,
            isDemo: false,
            kind: state.kind,
            activeDuration: state.hasStats ? state.stats.elapsed : nil,
            setCount: state.stats.sets > 0 && state.stats.sets <= reps ? state.stats.sets : nil
        )
    }

    // MARK: - Subscribers & Wrist Bridge

    private func emitLiveWristSample(_ sample: WristPoseSample, at timestamp: Date) async {
        for cont in wristContinuations.values {
            cont.yield(sample)
        }
        if let counter = attachedCounter {
            await counter.updateLiveWristSample(sample, receivedAt: timestamp)
        }
    }

    private func handleConnectionState(_ state: WatchConnectionState) {
        currentConnectionState = state
        for cont in connectionContinuations.values {
            cont.yield(state)
        }
    }

    private func broadcastLiveSnapshot() {
        let snapshot = makeLiveSnapshot()
        for cont in liveContinuations.values {
            cont.yield(snapshot)
        }
    }

    private func broadcastStoredSessions() async {
        let items = (try? await store.listDisplaySummaries()) ?? []
        for cont in storedContinuations.values {
            cont.yield(items)
        }
    }

    private func makeLiveSnapshot() -> WatchLiveSessionSnapshot? {
        guard let state = liveState else { return nil }
        // 旧表在力量训练中也会发计步数据。隐式会话用原始统计等待类型补全，仅过滤展示。
        var stats = state.stats
        if state.kind == .motion {
            stats.steps = 0
            stats.distance = 0
        }
        return WatchLiveSessionSnapshot(
            id: state.id,
            kind: state.kind,
            title: state.title,
            startDate: state.startDate,
            sampleRate: state.sampleRate,
            crownTowardHand: state.crownTowardHand,
            ended: state.ended,
            endMeta: state.endMeta,
            stats: stats,
            routePoints: state.routePoints,
            routeSummary: state.routeSummary,
            currentPaceSecondsPerKm: state.currentPace,
            sampleCount: state.samples.count,
            receivedChunks: state.receivedChunks,
            missingChunks: state.missingChunks,
            lastDataAt: state.lastDataAt,
            recentElevationDegrees: state.recentElevation,
            recentGyroDegPerSec: state.recentGyro,
            latestReport: state.latestReport,
            latestDebugPacket: state.latestDebugPacket
        )
    }

    private func removeConnectionSubscriber(_ token: UUID) {
        connectionContinuations[token] = nil
    }

    private func removeLiveSubscriber(_ token: UUID) {
        liveContinuations[token] = nil
    }

    private func removeStoredSubscriber(_ token: UUID) {
        storedContinuations[token] = nil
    }

    private func removeWristSubscriber(_ token: UUID) {
        wristContinuations[token] = nil
    }
}

// MARK: - System Implementations (WatchConnectivity & HealthKit)

#if canImport(WatchConnectivity)
/// 线程安全一次性 Continuation 包装，防止 `sendMessage` 的 `replyHandler` / `errorHandler` 重复恢复。
final class WatchCommandContinuation<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Value?, Never>?

    init(_ continuation: CheckedContinuation<Value?, Never>) {
        self.continuation = continuation
    }

    func resume(with value: Value?) {
        lock.lock()
        let cont = continuation
        continuation = nil
        lock.unlock()
        cont?.resume(returning: value)
    }
}

/// 完整的系统 `WCSessionDelegate` 实现：覆盖 LiveLink v1 全部 5 类接收回调并兼容旧 `"lymmaEvent"`。
final class SystemWatchLiveLinkTransport: NSObject, WatchLiveLinkTransport, WCSessionDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var onStateChange: (@Sendable (WatchConnectionState) -> Void)?
    private var onIncoming: (@Sendable (WatchLiveLinkIncoming) -> Void)?
    private let stagingFolder: URL
    private let usesSharedDelegate: Bool

    init(usesSharedDelegate: Bool = false, stagingFolder: URL = FileManager.default.temporaryDirectory.appending(path: "WatchLiveLinkStaging", directoryHint: .isDirectory)) {
        self.usesSharedDelegate = usesSharedDelegate
        self.stagingFolder = stagingFolder
        super.init()
    }

    var connectionState: WatchConnectionState {
        guard WCSession.isSupported() else { return .disconnected }
        let s = WCSession.default
        #if os(iOS)
        return WatchConnectionState(
            isSupported: true,
            isActivated: s.activationState == .activated,
            isPaired: s.activationState == .activated && s.isPaired,
            isWatchAppInstalled: s.activationState == .activated && s.isWatchAppInstalled,
            isReachable: s.activationState == .activated && s.isReachable
        )
        #else
        return WatchConnectionState(
            isSupported: true,
            isActivated: s.activationState == .activated,
            isPaired: true,
            isWatchAppInstalled: true,
            isReachable: s.activationState == .activated && s.isReachable
        )
        #endif
    }

    func setHandlers(
        onStateChange: @escaping @Sendable (WatchConnectionState) -> Void,
        onIncoming: @escaping @Sendable (WatchLiveLinkIncoming) -> Void
    ) {
        lock.lock()
        self.onStateChange = onStateChange
        self.onIncoming = onIncoming
        lock.unlock()
    }

    func activate() {
        guard !usesSharedDelegate, WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    func sendCommand(_ command: WatchLiveLink.Command, session: UUID? = nil) async -> WatchLiveLink.WatchStatus? {
        guard WCSession.isSupported() else { return nil }
        guard WCSession.default.activationState == .activated, WCSession.default.isReachable else { return nil }
        return await withCheckedContinuation { continuation in
            let once = WatchCommandContinuation(continuation)
            // WCSession 的迟到回调只消费一次，超时也不能补发暂停、结束等指令。
            DispatchQueue.global().asyncAfter(deadline: .now() + 5) { once.resume(with: nil) }
            let payload = WatchLiveLink.message(command, session: session)
            WCSession.default.sendMessage(
                payload,
                replyHandler: { reply in
                    once.resume(with: WatchLiveLink.WatchStatus(message: reply))
                },
                errorHandler: { _ in
                    once.resume(with: nil)
                }
            )
        }
    }

    func updateRunTarget(meters: Double) throws(TrainingFailure) {
        guard WCSession.isSupported() else { throw .unavailable }
        let session = WCSession.default
        guard session.activationState == .activated else { throw .unavailable }
        #if os(iOS)
        guard session.isPaired, session.isWatchAppInstalled else { throw .unavailable }
        #endif
        do {
            try session.updateApplicationContext(WatchLiveLink.runTargetContext(meters: meters))
        } catch {
            throw .unavailable
        }
    }

    // MARK: WCSessionDelegate

    func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: (any Error)?
    ) {
        notifyStateChange()
    }

    func sessionReachabilityDidChange(_ session: WCSession) {
        notifyStateChange()
    }

    #if os(iOS)
    func sessionWatchStateDidChange(_ session: WCSession) {
        notifyStateChange()
    }

    func sessionDidBecomeInactive(_ session: WCSession) {
        notifyStateChange()
    }

    func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
        notifyStateChange()
    }
    #endif

    /// 实时二进制动作块 `LSC1`（每 0.5 s 一块）：必须立即调用 `replyHandler(Data())`。
    func session(
        _ session: WCSession,
        didReceiveMessageData messageData: Data,
        replyHandler: @escaping (Data) -> Void
    ) {
        replyHandler(Data())
        guard let chunk = WatchLiveLink.decodeChunk(messageData) else { return }
        dispatchIncoming(.motionChunk(chunk))
    }

    func session(_ session: WCSession, didReceiveMessageData messageData: Data) {
        guard let chunk = WatchLiveLink.decodeChunk(messageData) else { return }
        dispatchIncoming(.motionChunk(chunk))
    }

    /// 带回复的控制/路线消息（`lsStart`、`lsRoute`、`lsEnd`）：必须立即调用 `replyHandler([:])`。
    func session(
        _ session: WCSession,
        didReceiveMessage message: [String: Any],
        replyHandler: @escaping ([String: Any]) -> Void
    ) {
        replyHandler([:])
        routeDictionary(message)
    }

    /// 无回复消息（`lsStat`、`live`）。
    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        routeDictionary(message)
    }

    /// 离线补发的 `lsStart` / `lsEnd`，同时兼容旧 `"lymmaEvent"`。
    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        if let legacyData = userInfo[JournalSyncAdapter.userInfoKey] as? Data {
            dispatchIncoming(.legacyEventData(legacyData))
            return
        }
        routeDictionary(userInfo)
    }

    /// 训练结束后的完整文件（`.lsms` / `.lsroute`）：必须在回调返回前同步移走 `file.fileURL`。
    func session(_ session: WCSession, didReceive file: WCSessionFile) {
        if let version = file.metadata?["v"] as? Int, version != WatchLiveLink.version { return }
        guard let metaString = file.metadata?["meta"] as? String,
              let metaData = metaString.data(using: .utf8),
              let meta = try? JSONDecoder.watchLiveLink.decode(WatchSessionMeta.self, from: metaData) else {
            return
        }
        let kind: WatchSessionKind = {
            if let raw = file.metadata?["kind"] as? String, let parsed = WatchSessionKind(rawValue: raw) {
                return parsed
            }
            return meta.resolvedKind
        }()

        do {
            try FileManager.default.createDirectory(at: stagingFolder, withIntermediateDirectories: true)
            let ext = kind == .route ? "lsroute" : "lsms"
            let stagedURL = stagingFolder.appending(path: "\(meta.id.uuidString)-\(UUID().uuidString).\(ext)")
            try FileManager.default.moveItem(at: file.fileURL, to: stagedURL)
            dispatchIncoming(.sessionFile(kind: kind, meta: meta, fileURL: stagedURL))
        } catch {
            return
        }
    }

    private func routeDictionary(_ message: [String: Any]) {
        if let event = WatchLiveLink.parse(message) {
            dispatchIncoming(.event(event))
        } else if let packet = WatchLivePacket(message: message) {
            dispatchIncoming(.livePacket(packet))
        }
    }

    func notifyStateChange() {
        let state = connectionState
        lock.lock()
        let handler = onStateChange
        lock.unlock()
        handler?(state)
    }

    private func dispatchIncoming(_ incoming: WatchLiveLinkIncoming) {
        lock.lock()
        let handler = onIncoming
        lock.unlock()
        handler?(incoming)
    }
}
#endif

#if canImport(HealthKit) && os(iOS)
private final class SendableWorkoutLaunchHealthStore: @unchecked Sendable {
    let store = HKHealthStore()
}

/// 通过 `HKHealthStore.startWatchApp(toHandle:)` 从 iPhone 冷启动 Apple Watch 训练会话。
struct SystemWatchWorkoutLauncher: WatchWorkoutLauncher {
    private let box = SendableWorkoutLaunchHealthStore()

    func startWatchWorkout(_ kind: WatchWorkoutLaunchKind) async throws(TrainingFailure) {
        guard HKHealthStore.isHealthDataAvailable() else { throw .unavailable }
        let config = HKWorkoutConfiguration()
        switch kind {
        case .strength:
            config.activityType = .traditionalStrengthTraining
            config.locationType = .indoor
        case .running:
            config.activityType = .running
            config.locationType = .outdoor
        case .free:
            config.activityType = .other
            config.locationType = .unknown
        }
        do {
            try await box.store.startWatchApp(toHandle: config)
        } catch let hkError as HKError {
            switch hkError.code {
            case .errorAuthorizationDenied, .errorAuthorizationNotDetermined:
                throw .denied
            default:
                throw .unavailable
            }
        } catch {
            throw .unavailable
        }
    }
}
#endif
