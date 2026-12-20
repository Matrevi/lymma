import Foundation
import Testing
import TrainingCore
@testable import LymmaPhone

private final class FakeWatchLiveLinkTransport: WatchLiveLinkTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var _state = WatchConnectionState(
        isSupported: true,
        isActivated: true,
        isPaired: true,
        isWatchAppInstalled: true,
        isReachable: true
    )
    private var onStateChange: (@Sendable (WatchConnectionState) -> Void)?
    private var onIncoming: (@Sendable (WatchLiveLinkIncoming) -> Void)?
    private var _commands: [WatchLiveLink.Command] = []
    private var _commandSessions: [UUID?] = []
    private var _runTargets: [Double] = []
    var nextStatus: WatchLiveLink.WatchStatus?

    var connectionState: WatchConnectionState {
        lock.lock(); defer { lock.unlock() }
        return _state
    }

    func setConnection(_ state: WatchConnectionState) {
        lock.withLock { _state = state }
    }

    var commands: [WatchLiveLink.Command] {
        lock.lock(); defer { lock.unlock() }
        return _commands
    }

    var commandSessions: [UUID?] { lock.withLock { _commandSessions } }

    var runTargets: [Double] {
        lock.lock(); defer { lock.unlock() }
        return _runTargets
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
        lock.lock()
        let state = _state
        let handler = onStateChange
        lock.unlock()
        handler?(state)
    }

    func sendCommand(_ command: WatchLiveLink.Command, session: UUID?) async -> WatchLiveLink.WatchStatus? {
        lock.withLock {
            _commands.append(command)
            _commandSessions.append(session)
            return nextStatus
        }
    }

    func updateRunTarget(meters: Double) throws(TrainingFailure) {
        lock.lock()
        _runTargets.append(meters)
        lock.unlock()
    }

    func simulateIncoming(_ incoming: WatchLiveLinkIncoming) {
        lock.lock()
        let handler = onIncoming
        lock.unlock()
        handler?(incoming)
    }
}

@Test func watchConnectionCheckDistinguishesSetupBeforeSending() async {
    let transport = FakeWatchLiveLinkTransport()
    let launcher = FakeWatchWorkoutLauncher()
    let bridge = WatchLiveLinkAdapter(transport: transport, launcher: launcher)
    #expect(WatchConnectionCheck(nil) == .waiting)
    #expect(WatchConnectionCheck(.disconnected) == .unsupported)
    let cases: [(WatchConnectionState, WatchConnectionCheck)] = [
        (.init(isSupported: true, isActivated: false, isPaired: false, isWatchAppInstalled: false, isReachable: false), .waiting),
        (.init(isSupported: true, isActivated: true, isPaired: false, isWatchAppInstalled: false, isReachable: false), .unpaired),
        (.init(isSupported: true, isActivated: true, isPaired: true, isWatchAppInstalled: false, isReachable: false), .undetected),
        (.init(isSupported: true, isActivated: true, isPaired: true, isWatchAppInstalled: true, isReachable: false), .unreachable)
    ]
    for (state, expected) in cases {
        // 模拟系统实况已变化但通知尚未到达。
        transport.setConnection(state)
        let result = await WatchConnectionCheck.run(using: bridge)
        #expect(result == expected)
    }
    #expect(WatchConnectionCheck.undetected.message.contains("我的手表"))
    #expect(WatchConnectionCheck.unreachable.message.contains("打开 Lymma"))
    #expect(transport.commands.isEmpty)
    #expect(launcher.launched.isEmpty)
    await bridge.shutdown()
}

@Test func watchConnectionCheckOnlyQueriesLiveStatus() async {
    let transport = FakeWatchLiveLinkTransport()
    let launcher = FakeWatchWorkoutLauncher()
    let bridge = WatchLiveLinkAdapter(transport: transport, launcher: launcher)
    #expect(WatchConnectionCheck(transport.connectionState) == .reachable)
    let cases: [(WatchLiveLink.WatchStatus?, WatchConnectionCheck)] = [
        (.init(ok: true, state: .idle), .responded),
        (.init(ok: true, state: .running, session: UUID(), kind: .motion), .responded),
        (.init(ok: false, state: .idle), .rejected),
        (nil, .noReply)
    ]
    for (reply, expected) in cases {
        transport.nextStatus = reply
        let result = await WatchConnectionCheck.run(using: bridge)
        #expect(result == expected)
    }
    #expect(transport.commands == Array(repeating: .status, count: cases.count))
    #expect(transport.commandSessions.allSatisfy { $0 == nil })
    #expect(launcher.launched.isEmpty)
    #expect(transport.runTargets.isEmpty)
    await bridge.shutdown()
}

@Test func watchEndCommandRequiresConfirmedSession() async {
    let transport = FakeWatchLiveLinkTransport()
    let adapter = WatchLiveLinkAdapter(transport: transport, launcher: FakeWatchWorkoutLauncher())
    let id = UUID()
    _ = await adapter.sendCommand(.end)
    _ = await adapter.sendCommand(.status)
    _ = await adapter.sendCommand(.end, session: id)
    await adapter.shutdown()
    _ = await adapter.sendCommand(.end, session: id)
    #expect(transport.commands == [.status, .end])
    #expect(transport.commandSessions == [nil, id])
}

private final class FakeWatchWorkoutLauncher: WatchWorkoutLauncher, @unchecked Sendable {
    private let lock = NSLock()
    private var _launched: [WatchWorkoutLaunchKind] = []

    var launched: [WatchWorkoutLaunchKind] {
        lock.lock(); defer { lock.unlock() }
        return _launched
    }

    func startWatchWorkout(_ kind: WatchWorkoutLaunchKind) async throws(TrainingFailure) {
        lock.withLock { _launched.append(kind) }
    }
}

private actor ScriptedUpperPoseSource: PoseFrameSource {
    private var continuation: AsyncStream<PoseStreamEvent>.Continuation?

    func start(frontCamera: Bool) async -> AsyncStream<PoseStreamEvent> {
        let (stream, cont) = AsyncStream<PoseStreamEvent>.makeStream()
        continuation = cont
        return stream
    }

    func emit(_ event: PoseStreamEvent) {
        continuation?.yield(event)
    }

    func stop() async {
        continuation?.finish()
        continuation = nil
    }
}

@Test func receivesLiveStrengthChunksSavesProvisionalThenOverwritesWithFinalFile() async throws {
    let tempRoot = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: tempRoot) }

    let transport = FakeWatchLiveLinkTransport()
    let launcher = FakeWatchWorkoutLauncher()
    let store = WatchSessionStore(folder: tempRoot.appending(path: "WatchSessions"))
    let fixedNow = Date(timeIntervalSince1970: 1_797_588_060)
    let adapter = WatchLiveLinkAdapter(
        transport: transport,
        launcher: launcher,
        store: store,
        now: { fixedNow },
        minimumLiveAnalysisInterval: 60
    )
    await adapter.activate()

    let sessionID = UUID()
    let startDate = Date(timeIntervalSince1970: 1_797_588_000)
    let start = WatchLiveLink.Start(
        id: sessionID,
        kind: .motion,
        title: "力量训练",
        startDate: startDate,
        sampleRate: 15,
        crownTowardHand: true
    )

    // 重复发送 lsStart 应幂等
    await adapter.receive(.event(.start(start)))
    await adapter.receive(.event(.start(start)))

    // 发送 3 块实时动作块，故意跳过 seq=1 模拟丢块，且乱序送达 seq=3 先于 seq=2
    func makeSamples(startIndex: Int, count: Int) -> [WatchMotionSample] {
        (0..<count).map { offset in
            let idx = startIndex + offset
            let t = Double(idx) / 15.0
            return WatchMotionSample(
                t: t,
                attitude: .identity,
                rotationRate: WatchVec3(0.5, 0, 0),
                userAcceleration: WatchVec3(0, 0, 0.3 * sin(t * 3.0)),
                gravity: WatchVec3(0, 0, -1)
            )
        }
    }

    await adapter.receive(.motionChunk(WatchLiveLink.Chunk(session: sessionID, seq: 0, firstIndex: 0, samples: makeSamples(startIndex: 0, count: 10))))
    await adapter.receive(.motionChunk(WatchLiveLink.Chunk(session: sessionID, seq: 3, firstIndex: 30, samples: makeSamples(startIndex: 30, count: 10))))
    await adapter.receive(.motionChunk(WatchLiveLink.Chunk(session: sessionID, seq: 2, firstIndex: 20, samples: makeSamples(startIndex: 20, count: 10))))
    await adapter.receive(.event(.stats(sessionID, WatchLiveLink.Stats(elapsed: 3.0, heartRate: 122, steps: 0, distance: 0, cadence: 0, energy: 4.5, reps: 3, sets: 1, inSet: true))))

    // 乱序补到 seq 2 后只缺 seq 1，重复的 2 不得重复计数。
    await adapter.receive(.motionChunk(WatchLiveLink.Chunk(session: sessionID, seq: 2, firstIndex: 20,
                                                         samples: makeSamples(startIndex: 20, count: 10))))
    let liveStream = await adapter.liveSessionSnapshots()
    var liveIter = liveStream.makeAsyncIterator()
    let snapshot = try #require(await liveIter.next() ?? nil)
    #expect(snapshot.id == sessionID)
    #expect(snapshot.sampleCount == 30)
    #expect(snapshot.receivedChunks == 3)
    #expect(snapshot.missingChunks == 1)
    #expect(snapshot.stats.heartRate == 122)

    // 收到 lsEnd -> 落盘临时版（isFinalFile == false）
    let endMeta = WatchSessionMeta(
        id: sessionID,
        startDate: startDate,
        endDate: fixedNow,
        sampleRate: 15,
        sampleCount: 30,
        activityName: "力量训练",
        activeEnergyKcal: 18.5,
        averageHeartRate: 118,
        maxHeartRate: 136,
        liveRepCount: 12,
        crownTowardHand: true,
        isHighRate: true,
        kind: .motion
    )
    await adapter.receive(.event(.end(endMeta)))
    let provisional = try #require(try await store.summary(for: sessionID))
    #expect(provisional.isFinalFile == false)
    #expect(provisional.meta.setCount == nil && provisional.meta.liveRepCount == 12)

    // 模拟训练后完整 .lsms 文件通过 transferFile 到达 -> 权威覆盖临时版（isFinalFile == true）
    let fullSamples = makeSamples(startIndex: 0, count: 90)
    let packed = try WatchMotionSampleCodec.compress(WatchMotionSampleCodec.encode(fullSamples))
    let stagedFile = tempRoot.appending(path: "staged-\(sessionID.uuidString).lsms")
    try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    try packed.write(to: stagedFile)

    var finalMeta = endMeta
    finalMeta.sampleCount = fullSamples.count
    await adapter.receive(.sessionFile(kind: .motion, meta: finalMeta, fileURL: stagedFile))

    let finalSummary = try #require(try await store.summary(for: sessionID))
    #expect(finalSummary.isFinalFile == true)
    #expect(try await adapter.loadSamples(sessionID: sessionID).count == 90)

    // 同一 ID 的截断文件不能破坏已保存的完整记录。
    try Data([0, 1, 2]).write(to: stagedFile)
    await #expect(throws: TrainingFailure.damagedStore) {
        _ = try await store.ingestFinalFile(at: stagedFile, kind: .motion, meta: finalMeta)
    }
    #expect(try await store.loadSamples(sessionID: sessionID).count == 90)
    #expect(FileManager.default.fileExists(atPath: stagedFile.path))

    // 重复收到临时落盘不得降级权威文件
    _ = try await store.saveProvisionalMotion(meta: endMeta, samples: makeSamples(startIndex: 0, count: 25))
    #expect(try await store.summary(for: sessionID)?.isFinalFile == true)
}

@Test func runningRouteSyncsIdempotentlyToLocalJournalAndAchievements() async throws {
    let tempRoot = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: tempRoot) }

    let journal = LocalJournal(folder: tempRoot.appending(path: "Journal"))
    let watchStore = WatchSessionStore(folder: tempRoot.appending(path: "WatchSessions"))
    let achievementStore = LocalAchievementStore(folder: tempRoot.appending(path: "Achievements"))
    let planStore = LocalPlanStore(folder: tempRoot.appending(path: "Plans"))
    let nutritionStore = LocalNutritionStore(folder: tempRoot.appending(path: "Nutrition"))
    let transport = FakeWatchLiveLinkTransport()
    let launcher = FakeWatchWorkoutLauncher()
    let counter = VisionPhoneCounter(source: ScriptedUpperPoseSource())
    let speaker = SpeechCueSpeaker(output: NoOpSpeechPort())
    let history = HealthKitHistory(source: EmptyHealthSource())
    let adapter = WatchLiveLinkAdapter(transport: transport, launcher: launcher, store: watchStore)

    let runtime = PhoneWatchRuntime(
        journal: journal,
        watchStore: watchStore,
        watchBridge: adapter,
        counter: counter,
        speaker: speaker,
        healthHistory: history,
        planStore: planStore,
        nutritionStore: nutritionStore,
        achievementStore: achievementStore
    )
    await runtime.start()

    // 构造一次 6 分钟（360 s >= 300 s 成就阈值）、1,200 m 跑步路线文件
    let runID = UUID()
    let start = Date(timeIntervalSince1970: 1_797_588_000)
    let end = start.addingTimeInterval(360)
    let metersPerDegLat = 111_320.0
    let routePoints = (0...360).map { sec in
        WatchRoutePoint(
            t: Double(sec),
            lat: 31.20 + Double(sec) * (1200.0 / 360.0) / metersPerDegLat,
            lon: 121.50,
            alt: 8.0,
            hAcc: 5.0,
            speed: 3.33,
            course: 0
        )
    }

    let routeData = try JSONEncoder().encode(routePoints)
    try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    let staged1 = tempRoot.appending(path: "run-1.lsroute")
    let staged2 = tempRoot.appending(path: "run-2.lsroute")
    try routeData.write(to: staged1)
    try routeData.write(to: staged2)

    let meta = WatchSessionMeta(
        id: runID,
        startDate: start,
        endDate: end,
        sampleRate: 0,
        sampleCount: routePoints.count,
        activityName: "跑步",
        steps: 900,
        distanceMeters: 1200,
        activeEnergyKcal: 85,
        averageHeartRate: 148,
        maxHeartRate: 162,
        kind: .route
    )

    // 上次登录的迟到文件没有本账号记录可补全，暂存原件必须保留。
    let later = WatchLiveLinkAdapter(transport: FakeWatchLiveLinkTransport(), launcher: launcher,
                                     store: watchStore, sessionIssued: end.addingTimeInterval(60))
    await later.receive(.sessionFile(kind: .route, meta: meta, fileURL: staged1))
    #expect(try await watchStore.summary(for: runID) == nil)
    #expect(FileManager.default.fileExists(atPath: staged1.path))

    // 模拟同一账号已有记录时重新登录后的补发，日记仍只保留一条。
    await adapter.receive(.sessionFile(kind: .route, meta: meta, fileURL: staged1))
    await later.receive(.sessionFile(kind: .route, meta: meta, fileURL: staged2))
    #expect(!FileManager.default.fileExists(atPath: staged2.path))

    let records = try await journal.activityRecords(in: DateInterval(start: .distantPast, end: .distantFuture))
    #expect(records.count == 1)
    #expect(records[0].id == runID)
    #expect(records[0].revision == 1)
    #expect(records[0].exerciseID == "outdoor_running")
    #expect((records[0].distanceMeters ?? 0) >= 1180)
    #expect(records[0].durationSeconds == 360)

    // 同步成就：单次 >= 300s 应解锁 badge-01，重复同步不重复弹窗
    let sync1 = try await runtime.syncAchievements()
    #expect(sync1.state.unlocked.contains(.badge01))
    #expect(sync1.state.pendingCelebrations.contains(.badge01))
    try await achievementStore.markCelebrationsShown([.badge01])
    let sync2 = try await runtime.syncAchievements()
    #expect(sync2.state.pendingCelebrations.isEmpty)
}

@Test func watchWristTelemetryBridgesToVisionPhoneCounterAndExpiresWhenStale() async throws {
    let tempRoot = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: tempRoot) }

    var currentTime = Date(timeIntervalSince1970: 1_797_588_000)
    let clock = MutableTestClock(initial: currentTime)
    let source = ScriptedUpperPoseSource()
    let counter = VisionPhoneCounter(source: source, now: { clock.now() })
    let transport = FakeWatchLiveLinkTransport()
    let launcher = FakeWatchWorkoutLauncher()
    let adapter = WatchLiveLinkAdapter(
        transport: transport,
        launcher: launcher,
        store: WatchSessionStore(folder: tempRoot.appending(path: "WatchSessions")),
        now: { clock.now() }
    )
    await adapter.attachCounter(counter)
    await adapter.setWatchWristSide(.right)

    let sessionID = UUID()
    await adapter.receive(.event(.start(WatchLiveLink.Start(
        id: sessionID,
        kind: .motion,
        title: "力量训练",
        startDate: currentTime,
        sampleRate: 15,
        crownTowardHand: true
    ))))

    // 第一帧建立中立基线（elevation ≈ 0°），第二帧屈腕 30°（sin(30°)=0.5）超过划船 18° 阈值
    let neutral = WatchMotionSample(
        t: 0,
        attitude: .identity,
        rotationRate: .zero,
        userAcceleration: .zero,
        gravity: WatchVec3(0, 0, -1)
    )
    let flexed = WatchMotionSample(
        t: 0.5,
        attitude: .identity,
        rotationRate: .zero,
        userAcceleration: .zero,
        gravity: WatchVec3(-0.5, 0, -0.866)
    )
    await adapter.receive(.motionChunk(WatchLiveLink.Chunk(session: sessionID, seq: 0, firstIndex: 0, samples: [neutral])))
    await adapter.receive(.motionChunk(WatchLiveLink.Chunk(session: sessionID, seq: 1, firstIndex: 1, samples: [flexed])))

    let sample = try #require(await counter.freshWatchWristSample())
    #expect(sample.side == .right)
    let flexion = try #require(sample.flexionDegrees)
    #expect(abs(flexion - 30) < 0.1)
    let overlays = await counter.poseOverlays()
    let stateStream = await counter.startAutomatic()
    var overlayIter = overlays.makeAsyncIterator()
    var stateIter = stateStream.makeAsyncIterator()
    _ = await stateIter.next() // calibrating

    // 纯视觉上肢帧可使用有效腕部样本。P6 只呈现骨架，不再提示错误。
    let rowArmLow = ArmLandmarks2D(
        shoulder: PosePoint2D(x: 0.5, y: 0.65, confidence: 0.95),
        elbow: PosePoint2D(x: 0.5, y: 0.42, confidence: 0.95),
        wrist: PosePoint2D(x: 0.5, y: 0.22, confidence: 0.95)
    )
    let rowArmHigh = ArmLandmarks2D(
        shoulder: PosePoint2D(x: 0.5, y: 0.65, confidence: 0.95),
        elbow: PosePoint2D(x: 0.5, y: 0.68, confidence: 0.95),
        wrist: PosePoint2D(x: 0.5, y: 0.48, confidence: 0.95)
    )
    let torso = TorsoLandmarks2D(rightShoulder: rowArmLow.shoulder,
                                 rightHip: PosePoint2D(x: 0.8, y: 0.65, confidence: 0.95))
    // 首次完整回程后锁定动作。
    for (index, y) in [0.42, 0.6, 0.68, 0.60, 0.42].enumerated() {
        let arm = ArmLandmarks2D(shoulder: rowArmLow.shoulder,
                                 elbow: PosePoint2D(x: 0.57, y: y, confidence: 0.95),
                                 wrist: PosePoint2D(x: 0.57, y: y - 0.2, confidence: 0.95))
        await source.emit(.upperBodyFrame(UpperBodyPoseFrame2D(timestampMs: Int64(index * 400), personCount: 1,
                                                               rightArm: arm, torso: torso)))
        _ = await stateIter.next()
    }
    #expect(await counter.recognizedExerciseID == "single_arm_dumbbell_row")
    await source.emit(.upperBodyFrame(UpperBodyPoseFrame2D(timestampMs: 2_100, personCount: 1,
                                                           rightArm: rowArmHigh, torso: torso)))
    _ = await stateIter.next()
    await source.emit(.upperBodyFrame(UpperBodyPoseFrame2D(timestampMs: 2_600, personCount: 1,
                                                           rightArm: rowArmLow, torso: torso)))
    _ = await stateIter.next()
    let overlay = try #require(await overlayIter.next())
    #expect(overlay.timestampMs == 2_600)
    #expect(!overlay.joints.isEmpty)
    #expect(overlay.activeCueID == nil)
    #expect(overlay.activeCueRegion == nil)

    // 模拟手表断联超过 1.5 s，确认陈旧样本不会误触发；同时验证指令、目标距离和冷启动
    currentTime = currentTime.addingTimeInterval(1.5)
    clock.set(currentTime)
    #expect(await counter.freshWatchWristSample() == sample)
    clock.set(currentTime.addingTimeInterval(0.01))
    #expect(await counter.freshWatchWristSample() == nil)

    transport.nextStatus = WatchLiveLink.WatchStatus(ok: true, state: .paused, session: sessionID, kind: .motion, title: "力量训练", elapsed: 15)
    let status = await adapter.sendCommand(.pause)
    #expect(status?.state == .paused)
    #expect(transport.commands == [.pause])

    try await adapter.setRunTarget(meters: 5000)
    #expect(transport.runTargets == [5000])

    try await adapter.launchWatchWorkout(.strength)
    #expect(launcher.launched == [.strength])

    await counter.stop()
}

// MARK: - Minimal Test Doubles

private final class MutableTestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date
    init(initial: Date) { self.current = initial }
    func now() -> Date { lock.lock(); defer { lock.unlock() }; return current }
    func set(_ date: Date) { lock.lock(); current = date; lock.unlock() }
}

private final class NoOpSpeechPort: SpeechOutputPort, @unchecked Sendable {
    func duckBackgroundAudio() {}
    func restoreBackgroundAudio() {}
    func speak(_ text: String, onFinished: @escaping @Sendable () -> Void) { onFinished() }
    func stopSpeaking() {}
}

private struct EmptyHealthSource: HealthWorkoutDataSource {
    func isAvailable() -> Bool { true }
    func requestReadAuthorization() async throws(TrainingFailure) {}
    func fetchWorkouts(in interval: DateInterval) async throws(TrainingFailure) -> [RawHealthWorkout] { [] }
}

@Test func watchDemoDoesNotCreateJournalEntriesOrAchievements() async throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let journal = LocalJournal(folder: root.appending(path: "Journal"))
    let store = WatchSessionStore(folder: root.appending(path: "WatchSessions"))
    let date = Date(timeIntervalSince1970: 1_700_000_000)
    let meta = WatchSessionMeta(id: UUID(), startDate: date, endDate: date.addingTimeInterval(600),
                                sampleRate: 0, sampleCount: 1, activityName: "跑步",
                                distanceMeters: 1_200, isDemo: true, kind: .route)
    let points = [WatchRoutePoint(t: 0, lat: 0, lon: 0, alt: 0, hAcc: 2, speed: 0, course: 0)]
    let staged = root.appending(path: "demo.lsroute")
    try JSONEncoder().encode(points).write(to: staged)
    let provisional = try await store.saveProvisionalRoute(meta: meta, points: points, journal: journal)
    #expect(provisional == nil)
    do {
        _ = try await store.ingestFinalFile(at: staged, kind: .route, meta: meta, journal: journal)
        Issue.record("演示记录进入正式存储")
    } catch {
        #expect(error == .invalidInput)
    }
    #expect(try await store.listSummaries().isEmpty)
    #expect(try await store.achievementWorkoutSamples().isEmpty)
    #expect(try await journal.activityRecords(in: DateInterval(start: .distantPast, end: .distantFuture)).isEmpty)
}

private final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date
    init(_ start: Date) { current = start }
    var now: Date {
        get { lock.lock(); defer { lock.unlock() }; return current }
        set { lock.lock(); current = newValue; lock.unlock() }
    }
}

@Test(arguments: [20, 21])
func unfinishedLiveSessionEndsAtLastDataWhenNextSessionStarts(sampleCount: Int) async throws {
    let tempRoot = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: tempRoot) }
    let store = WatchSessionStore(folder: tempRoot.appending(path: "WatchSessions"))
    let begin = Date(timeIntervalSince1970: 1_797_588_000)
    let clock = TestClock(begin)
    let adapter = WatchLiveLinkAdapter(transport: FakeWatchLiveLinkTransport(), launcher: FakeWatchWorkoutLauncher(),
                                       store: store, now: { clock.now }, minimumLiveAnalysisInterval: 600)
    await adapter.activate()

    let first = UUID()
    await adapter.receive(.event(.start(WatchLiveLink.Start(id: first, kind: .motion, title: "力量训练", startDate: begin,
                                                            sampleRate: 15, crownTowardHand: true))))
    // 最后一次收到数据在开始后 90 秒，手表上报的有效时长为 80 秒（含 10 秒暂停）。
    clock.now = begin.addingTimeInterval(90)
    let samples = (0..<sampleCount).map { index in
        WatchMotionSample(t: Double(index) / 15, attitude: .identity, rotationRate: WatchVec3(0.4, 0, 0),
                          userAcceleration: WatchVec3(0, 0, 0.2), gravity: WatchVec3(0, 0, -1))
    }
    await adapter.receive(.motionChunk(.init(session: first, seq: 1, firstIndex: 10, samples: Array(samples.dropFirst(10)))))
    await adapter.receive(.event(.stats(first, WatchLiveLink.Stats(elapsed: 80, heartRate: 118, steps: 40, distance: 0,
                                                                   cadence: 0, energy: 6, reps: 16, sets: 2, inSet: false))))
    // 旧序号的补采只补齐历史，调试包没有场次 ID，两者都不能改变收尾时刻。
    clock.now = begin.addingTimeInterval(1_200)
    await adapter.receive(.motionChunk(.init(session: first, seq: 0, firstIndex: 0, samples: Array(samples.prefix(10)))))
    await adapter.receive(.livePacket(.init(mode: "diag")))
    var live = await adapter.liveSessionSnapshots().makeAsyncIterator()
    let snapshot = try #require(await live.next() ?? nil)
    #expect(snapshot.stats.steps == 0 && snapshot.sampleCount == sampleCount)
    #expect(snapshot.lastDataAt == begin.addingTimeInterval(90))

    // 没收到结束消息，一小时后下一场开始才收尾。
    clock.now = begin.addingTimeInterval(3_600)
    await adapter.receive(.event(.start(WatchLiveLink.Start(id: UUID(), kind: .motion, title: "力量训练",
                                                            startDate: clock.now, sampleRate: 15,
                                                            crownTowardHand: true))))
    let summary = try await store.listSummaries().first { $0.id == first }
    if sampleCount == 20 {
        #expect(summary == nil)
        return
    }
    let saved = try #require(summary)
    #expect(!saved.isFinalFile)
    #expect(saved.meta.endDate == begin.addingTimeInterval(90))
    #expect(saved.meta.activeDuration == 80 && saved.meta.setCount == 2)
    #expect(saved.meta.trainingDuration == 80 && saved.meta.steps == 0 && saved.meta.distanceMeters == 0)
}

private func interruptMotion(_ adapter: WatchLiveLinkAdapter, at start: Date, stats: WatchLiveLink.Stats?) async throws -> UUID {
    let id = UUID()
    await adapter.receive(.event(.start(.init(id: id, kind: .motion, title: "力量训练", startDate: start,
                                             sampleRate: 15, crownTowardHand: true))))
    let samples = (0..<21).map {
        WatchMotionSample(t: Double($0) / 15, attitude: .identity, rotationRate: .zero,
                          userAcceleration: .zero, gravity: WatchVec3(0, 0, -1))
    }
    await adapter.receive(.motionChunk(.init(session: id, seq: 0, firstIndex: 0, samples: samples)))
    if let stats {
        await adapter.receive(.event(.stats(id, stats)))
        await adapter.receive(.event(.stats(id, .init(elapsed: 1, reps: 4, sets: 1))))
    }
    await adapter.receive(.livePacket(.init(mode: "workout", reps: 99, sets: 9, inSet: true)))
    var live = await adapter.liveSessionSnapshots().makeAsyncIterator()
    let snapshot = try #require(await live.next() ?? nil)
    #expect(snapshot.stats == (stats ?? WatchLiveLink.Stats()))
    await adapter.receive(.event(.start(.init(id: UUID(), kind: .motion, title: "力量训练",
                                             startDate: start.addingTimeInterval(900),
                                             sampleRate: 15, crownTowardHand: true))))
    return id
}

@Test func watchProvisionalMotionCountsOnlyStartedSets() async throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = WatchSessionStore(folder: root)
    let start = Date(timeIntervalSince1970: 1_797_588_000)
    let cases: [(stats: WatchLiveLink.Stats?, expectedSets: Int?)] = [
        (nil, nil),
        (.init(elapsed: 600, reps: 0, sets: 0, inSet: true), nil),
        (.init(elapsed: 600, reps: 0, sets: 1, inSet: false), nil),
        (.init(elapsed: 600, reps: 1, sets: 0, inSet: true), 1),
        (.init(elapsed: 600, reps: 350, sets: 1, inSet: true), 2),
        (.init(elapsed: 600, reps: 350, sets: 1, inSet: false), 1),
        (.init(elapsed: 600, reps: 3, sets: 3, inSet: true), 3),
        (.init(elapsed: 600, reps: 3, sets: -1, inSet: true), nil),
        (.init(elapsed: 600, reps: 3, sets: .max, inSet: true), nil)
    ]
    for (stats, expectedSets) in cases {
        let adapter = WatchLiveLinkAdapter(transport: FakeWatchLiveLinkTransport(), launcher: FakeWatchWorkoutLauncher(),
                                           store: store, now: { start.addingTimeInterval(600) })
        let id = try await interruptMotion(adapter, at: start, stats: stats)
        let saved = try #require(try await store.summary(for: id))
        #expect(!saved.isFinalFile)
        #expect(saved.meta.setCount == expectedSets)
        #expect(saved.meta.liveRepCount == (stats?.reps ?? 0))
    }
}

@Test func watchProvisionalMotionYieldsToLateEndAndFinalFile() async throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = WatchSessionStore(folder: root)
    let start = Date(timeIntervalSince1970: 1_797_588_000)
    let adapter = WatchLiveLinkAdapter(transport: FakeWatchLiveLinkTransport(), launcher: FakeWatchWorkoutLauncher(),
                                       store: store, now: { start.addingTimeInterval(600) })
    let id = try await interruptMotion(adapter, at: start, stats: .init(elapsed: 600, reps: 11, sets: 1, inSet: true))
    let provisional = try #require(try await store.summary(for: id))
    #expect(provisional.meta.setCount == 2 && provisional.meta.liveRepCount == 11)

    var end = provisional.meta
    end.setCount = 3
    end.liveRepCount = 24
    await adapter.receive(.event(.end(end)))
    let corrected = try #require(try await store.summary(for: id))
    #expect(!corrected.isFinalFile && corrected.meta == end)

    var final = end
    final.setCount = 4
    final.liveRepCount = 30
    let samples = try await store.loadSamples(sessionID: id)
    let file = root.appending(path: "final.lsms")
    try WatchMotionSampleCodec.compress(WatchMotionSampleCodec.encode(samples)).write(to: file)
    await adapter.receive(.sessionFile(kind: .motion, meta: final, fileURL: file))
    await adapter.receive(.event(.end(end)))
    let saved = try #require(try await store.summary(for: id))
    #expect(saved.isFinalFile && saved.meta == final)
    #expect(try await store.listSummaries().count == 1)
    var live = await adapter.liveSessionSnapshots().makeAsyncIterator()
    let current = try #require(await live.next() ?? nil)
    #expect(current.id != id && !current.ended)
}

@Test func watchProvisionalRouteKeepsStepsAndRejectsStaleTimestamps() async throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = WatchSessionStore(folder: root)
    let begin = Date(timeIntervalSince1970: 1_797_588_000)
    let clock = TestClock(begin)
    let adapter = WatchLiveLinkAdapter(transport: FakeWatchLiveLinkTransport(), launcher: FakeWatchWorkoutLauncher(),
                                       store: store, now: { clock.now })
    let run = UUID()
    let next = UUID()
    await adapter.receive(.event(.start(.init(id: run, kind: .route, title: "跑步", startDate: begin,
                                             sampleRate: 0, crownTowardHand: true))))
    clock.now = begin.addingTimeInterval(90)
    let stats = WatchLiveLink.Stats(elapsed: 60, steps: 85, reps: 11, sets: 1, inSet: true)
    await adapter.receive(.event(.stats(run, stats)))
    clock.now = begin.addingTimeInterval(900)
    await adapter.receive(.event(.stats(run, stats)))
    await adapter.receive(.livePacket(.init(mode: "workout")))
    clock.now = begin.addingTimeInterval(1_200)
    await adapter.receive(.event(.start(.init(id: next, kind: .motion, title: "力量训练", startDate: clock.now,
                                             sampleRate: 15, crownTowardHand: true))))
    let short = try #require(try await store.summary(for: run))
    #expect(short.meta.steps == 85 && short.preferredDistance == 0)
    #expect(short.meta.setCount == nil && short.meta.liveRepCount == 0)
    #expect(short.meta.endDate == begin.addingTimeInterval(90) && short.meta.trainingDuration == 60)
}

@Test func watchEndSummarySurvivesMissingPacketsAndFinalFile() async throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let journal = LocalJournal(folder: root.appending(path: "Journal"))
    let store = WatchSessionStore(folder: root.appending(path: "WatchSessions"))
    let start = Date(timeIntervalSince1970: 1_797_588_000)
    let end = start.addingTimeInterval(120)
    let adapter = WatchLiveLinkAdapter(transport: FakeWatchLiveLinkTransport(), launcher: FakeWatchWorkoutLauncher(),
                                       store: store, now: { end }, sessionIssued: start.addingTimeInterval(-1))
    await adapter.attachJournal(journal)

    // 仅有统计包时无法确定运动类型。结束摘要即使早于完整文件，也能更正类型并记录实际距离。
    let run = WatchSessionMeta(startDate: start, endDate: end, sampleRate: 0, sampleCount: 0,
                               activityName: "跑步", steps: 180, distanceMeters: 400, kind: .route, activeDuration: 90)
    await adapter.receive(.event(.stats(run.id, .init(elapsed: 80, distance: 370))))
    // 用临时文件占住存储目录，模拟首条结束消息落盘失败。恢复后同一条消息能重试。
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let blocked = root.appending(path: "WatchSessions")
    try Data().write(to: blocked)
    await adapter.receive(.event(.end(run)))
    try FileManager.default.removeItem(at: blocked)
    #expect(try await store.summary(for: run.id) == nil)
    await adapter.receive(.event(.end(run)))
    await adapter.receive(.event(.end(run)))
    var live = await adapter.liveSessionSnapshots().makeAsyncIterator()
    let snapshot = try #require(await live.next() ?? nil)
    #expect(snapshot.ended && snapshot.kind == .route && snapshot.stats.elapsed == 90)
    #expect(snapshot.stats.distance == 400)
    let saved = try #require(try await store.summary(for: run.id))
    #expect(!saved.isFinalFile && saved.meta.trainingDuration == 90 && saved.preferredDistance == 400)
    let range = DateInterval(start: .distantPast, end: .distantFuture)
    let initial = try await journal.activityRecords(in: range)
    #expect(initial.count == 1 && initial.first?.revision == 1 && initial.first?.durationSeconds == 90)
    #expect(initial.first?.distanceMeters == 400)

    var authoritative = run
    authoritative.activeDuration = 87
    authoritative.distanceMeters = 385
    let file = root.appending(path: "final.lsroute")
    try JSONEncoder().encode([WatchRoutePoint]()).write(to: file)
    await adapter.receive(.sessionFile(kind: .route, meta: authoritative, fileURL: file))
    await adapter.receive(.event(.end(run)))
    let final = try #require(try await store.summary(for: run.id))
    #expect(final.isFinalFile && final.meta.trainingDuration == 87 && final.preferredDistance == 385)
    let records = try await journal.activityRecords(in: range)
    #expect(records.count == 1 && records.first?.revision == 2 && records.first?.durationSeconds == 87)
    #expect(records.first?.distanceMeters == 385)

    // 完全错过实时采样的力量训练只保留手表摘要，不制造日记中的已确认组。
    let strength = WatchSessionMeta(startDate: start, endDate: end, sampleRate: 15, sampleCount: 1500,
                                    activityName: "力量训练", liveRepCount: 24, kind: .motion,
                                    activeDuration: 100, setCount: 3)
    await adapter.receive(.event(.end(strength)))
    await adapter.receive(.event(.end(strength)))
    let motion = try #require(try await store.summary(for: strength.id))
    #expect(!motion.isFinalFile && motion.meta.trainingDuration == 100)
    #expect(motion.meta.setCount == 3 && motion.meta.liveRepCount == 24)
    #expect(motion.meta.sampleCount == 0 && motion.totalReps == 0)
    #expect(try await journal.sets(in: range).isEmpty)
    #expect(try await store.listSummaries().count == 2)

    try await adapter.deleteSession(sessionID: strength.id)
    let reopened = WatchSessionStore(folder: blocked)
    let restarted = WatchLiveLinkAdapter(transport: FakeWatchLiveLinkTransport(),
                                         launcher: FakeWatchWorkoutLauncher(), store: reopened)
    await restarted.receive(.event(.end(strength)))
    #expect(try await reopened.summary(for: strength.id) == nil)
    #expect(try await reopened.listSummaries().count == 1)
}

@Test func watchLateEndPreservesDataAndDoesNotReplaceActiveWorkout() async throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let start = Date(timeIntervalSince1970: 1_797_588_000)
    let clock = TestClock(start.addingTimeInterval(120))
    let store = WatchSessionStore(folder: root)
    let adapter = WatchLiveLinkAdapter(transport: FakeWatchLiveLinkTransport(), launcher: FakeWatchWorkoutLauncher(),
                                       store: store, now: { clock.now }, sessionIssued: start.addingTimeInterval(-1))
    let run = UUID()
    let next = UUID()
    let points = (0...100).map { t in
        WatchRoutePoint(t: Double(t), lat: Double(t) * 0.00002, lon: 0, alt: 0, hAcc: 3, speed: 2, course: 0)
    }
    await adapter.receive(.event(.stats(run, .init(elapsed: 110, steps: 190, distance: 180))))
    await adapter.receive(.event(.route(run, points)))
    clock.now = start.addingTimeInterval(150)
    await adapter.receive(.event(.stats(run, .init(elapsed: 40, steps: 50, distance: 40))))
    await adapter.receive(.event(.route(run, points)))
    clock.now = start.addingTimeInterval(500)
    await adapter.receive(.event(.start(.init(id: next, kind: .motion, title: "力量训练", startDate: clock.now,
                                             sampleRate: 15, crownTowardHand: true))))
    let first = try #require(try await store.summary(for: run))
    #expect(first.meta.resolvedKind == .route && first.meta.steps == 190)
    #expect(first.meta.trainingDuration == 110 && first.meta.endDate == start.addingTimeInterval(120))
    #expect((first.routeSummary?.distance ?? 0) > 180 && first.preferredDistance == 180)

    let late = WatchSessionMeta(id: run, startDate: start, endDate: start.addingTimeInterval(140),
                                sampleRate: 0, sampleCount: 115, activityName: "跑步",
                                distanceMeters: 205, kind: .route, activeDuration: 125)
    await adapter.receive(.event(.end(late)))
    await adapter.receive(.event(.end(late)))
    let corrected = try #require(try await store.summary(for: run))
    #expect(corrected.meta.trainingDuration == 125 && corrected.preferredDistance == 205)
    #expect(try await store.loadRoute(sessionID: run).count == points.count)
    var live = await adapter.liveSessionSnapshots().makeAsyncIterator()
    let current = try #require(await live.next() ?? nil)
    #expect(current.id == next && !current.ended)
    var invalid = late
    invalid.id = UUID()
    invalid.startDate = start.addingTimeInterval(-3600)
    await adapter.receive(.event(.end(invalid)))
    invalid = late
    invalid.id = UUID()
    invalid.isDemo = true
    await adapter.receive(.event(.end(invalid)))
    #expect(try await store.listSummaries().count == 1)
}

struct WatchSessionStoreTests {
    private struct Index: Encodable {
        let schema = 1
        var sessions: [UUID: WatchStoredSessionSummary] = [:]
    }

    /// 旧报告保留全部候选，仅第一组的前 strong 次有明确行程。
    private func report(_ sizes: [Int], strong: Int = 0, live: Int = 0, recovered: Bool = false) -> WatchSessionReport {
        let start = Date(timeIntervalSince1970: 1_797_588_000)
        let meta = WatchSessionMeta(startDate: start, endDate: start.addingTimeInterval(400),
                                    sampleRate: 15, sampleCount: 6000,
                                    activityName: recovered ? "训练（已恢复）" : "力量训练",
                                    liveRepCount: live, setCount: live > 0 ? 1 : nil)
        var sets: [WatchSetReport] = []
        var time = 0.0
        for size in sizes {
            let begin = time
            var reps: [WatchRepReport] = []
            for i in 0..<size {
                let travel = sets.isEmpty && i < strong ? 0.20 : 0.04
                reps.append(WatchRepReport(index: i + 1, startTime: time, endTime: time + 1, rangeOfMotion: travel,
                                           pathLength: 2 * travel, peakVelocity: 0.15, meanConcentricVelocity: 0.1,
                                           peakAcceleration: 1, rateOfForce: 2, timeToPeakVelocity: 0.5,
                                           peakAngularVelocity: 0, peakPowerPerKg: 1, elevationRange: 0, rollRange: 0,
                                           explosiveness: 4, trajectory: [], velocityCurve: [], accelerationCurve: []))
                time += 1
            }
            sets.append(WatchSetReport(index: sets.count + 1, startTime: begin, endTime: time, signalKind: .displacement,
                                       period: 1, axis: WatchVec3(0, 0, 1), reps: reps, velocityLossPercent: 0,
                                       averageRangeOfMotion: 0.04, averagePeakVelocity: 0.15, bestExplosiveness: 4))
            time += 5
        }
        return WatchSessionReport(meta: meta, analyzerVersion: 2, analyzedAt: meta.endDate, sets: sets,
                                  totalReps: sizes.reduce(0, +), totalHandTravel: 2, activeTime: 350,
                                  peakExplosiveness: 4, waveform: WatchWaveformSeries())
    }

    private func write(_ reports: [WatchSessionReport], to root: URL, final: Bool = true) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        var index = Index()
        // 允许训练同时开始。保存时间各异，避免完全相同的排序键使索引重读顺序随机变化。
        for (offset, original) in reports.enumerated() {
            var report = original
            report.analyzedAt.addTimeInterval(Double(offset))
            index.sessions[report.id] = WatchStoredSessionSummary(
                id: report.id, meta: report.meta, totalSets: report.sets.count, totalReps: report.totalReps,
                totalHandTravelMeters: report.totalHandTravel, peakExplosiveness: report.peakExplosiveness,
                routeSummary: nil, isFinalFile: final, storedAt: report.analyzedAt
            )
            try JSONEncoder.watchLiveLink.encode(report).write(to: root.appending(path: report.id.uuidString + ".report.json"))
        }
        try JSONEncoder.watchLiveLink.encode(index).write(to: root.appending(path: "sessions_index.json"))
    }

    @Test func restoredSessionsStaySeparateAndReviewIsReadOnly() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let first = report([90, 90], recovered: true)
        let second = report([90, 90], strong: 8, recovered: true)
        let normal = report([4], strong: 4, live: 4)
        try write([first, second, normal], to: root)
        let store = WatchSessionStore(folder: root)
        let originals = try await store.listSummaries()
        let rewards = try await store.achievementWorkoutSamples()
        let files = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
        let bytes = try files.map { try Data(contentsOf: $0) }
        let adapter = WatchLiveLinkAdapter(transport: FakeWatchLiveLinkTransport(), launcher: FakeWatchWorkoutLauncher(),
                                           store: store)
        var stream = await adapter.storedSessions().makeAsyncIterator()
        let initial = try #require(await stream.next())
        #expect(initial.count == 3)
        let weak = try #require(initial.first { $0.id == first.id })
        let mixed = try #require(initial.first { $0.id == second.id })
        #expect(weak.totalSets == 0 && weak.totalReps == 0)
        #expect(mixed.totalSets == 1 && mixed.totalReps == 8)
        #expect(mixed.meta == second.meta && mixed.totalHandTravelMeters == second.totalHandTravel)
        #expect(initial.first { $0.id == normal.id }?.meta == normal.meta)
        await adapter.activate()
        let refreshed = try #require(await stream.next())
        await adapter.shutdown()
        #expect(Set(refreshed.map(\.id)) == Set(initial.map(\.id)))
        #expect(refreshed.first { $0.id == second.id } == mixed)
        #expect(try await store.listSummaries() == originals)
        #expect(try await store.achievementWorkoutSamples() == rewards)
        #expect(try await store.loadReport(sessionID: first.id) == first)
        #expect(try files.map { try Data(contentsOf: $0) } == bytes)
    }

    @Test func completeReportsCanDisproveLargeLiveCounts() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let legacy = report([350], live: 349)
        var current = report([], live: 349)
        current.analyzerVersion = 3
        current.rejectedMotionCount = 350
        var partial = report([8], strong: 8, live: 350)
        partial.analyzerVersion = 3
        partial.rejectedMotionCount = 342
        let offline = report([350])
        let mixed = report([100, 101], strong: 10)
        try write([legacy, current, partial, offline, mixed], to: root)
        let store = WatchSessionStore(folder: root)
        let display = try await store.listDisplaySummaries()
        for (fixture, kept) in [(legacy, 0), (current, 0), (partial, 8), (offline, 0), (mixed, 10)] {
            let item = try #require(display.first { $0.id == fixture.id })
            #expect(item.totalReps == kept)
            #expect(item.totalSets == (kept == 0 ? 0 : 1))
            #expect(item.meta.liveRepCount == 0 && item.meta.setCount == nil)
            #expect(try await store.summary(for: fixture.id)?.meta == fixture.meta)
        }
    }

    @Test func uncertainOrIncompleteEvidencePreservesOriginalCounts() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = WatchSessionStore(folder: root)
        var noSamples = report([20], recovered: true)
        noSamples.meta.sampleCount = 0
        var grouped = report([350], live: 350)
        grouped.meta.setCount = 5
        var route = report([350])
        route.meta.kind = .route
        var demo = report([350])
        demo.meta.isDemo = true
        var cases = [noSamples, grouped, route, demo, report([100, 100]), report([350], strong: 350),
                     report([8], live: 350), report([350], strong: 350, live: 349)]
        for rejected in [nil, -1, 0, 341, Int.max] {
            var current = report([8], strong: 8, live: 350)
            current.analyzerVersion = 3
            current.rejectedMotionCount = rejected
            cases.append(current)
        }
        try write(cases, to: root)
        let original = try await store.listSummaries()
        #expect(try await store.listDisplaySummaries() == original)
        try write([report([350], live: 349)], to: root, final: false)
        let provisional = try await store.listSummaries()
        #expect(try await store.listDisplaySummaries() == provisional)
    }

    @Test func missingDamagedOrMismatchedReportsDoNotChangeDisplay() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = report([110])
        try write([source], to: root)
        let file = root.appending(path: source.id.uuidString + ".report.json")
        let store = WatchSessionStore(folder: root)
        let originals = try await store.listSummaries()
        #expect(try await store.listDisplaySummaries().first?.totalReps == 0)
        try FileManager.default.removeItem(at: file)
        #expect(try await store.listDisplaySummaries() == originals)
        try Data("!".utf8).write(to: file)
        #expect(try await store.listDisplaySummaries() == originals)
        let changes: [(inout WatchSessionReport) -> Void] = [
            { $0.meta.id = UUID() }, { $0.meta.sampleCount += 1 }, { $0.analyzedAt.addTimeInterval(1) },
            { $0.analyzerVersion = 4 }, { $0.sets.removeAll() }, { $0.totalReps += 1 },
            { $0.sets[0].reps.removeLast() }, { $0.sets[0].reps[0].index = 2 }
        ]
        for change in changes {
            var invalid = source
            change(&invalid)
            try JSONEncoder.watchLiveLink.encode(invalid).write(to: file)
            #expect(try await store.listDisplaySummaries() == originals)
        }
    }
}
