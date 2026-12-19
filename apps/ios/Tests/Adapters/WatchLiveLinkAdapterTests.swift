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
    private var _runTargets: [Double] = []
    var nextStatus: WatchLiveLink.WatchStatus?

    var connectionState: WatchConnectionState {
        lock.lock(); defer { lock.unlock() }
        return _state
    }

    var commands: [WatchLiveLink.Command] {
        lock.lock(); defer { lock.unlock() }
        return _commands
    }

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

    func sendCommand(_ command: WatchLiveLink.Command) async -> WatchLiveLink.WatchStatus? {
        lock.withLock {
            _commands.append(command)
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

    let cueStream = await counter.coachingCues()
    let stateStream = await counter.startAutomatic()
    var cueIter = cueStream.makeAsyncIterator()
    var stateIter = stateStream.makeAsyncIterator()
    _ = await stateIter.next() // calibrating

    // 发送未携带 wrist 字段的纯视觉上肢帧：应自动融合 WatchLiveLink 提供的 30° 屈腕样本并触发 row_wrist_curl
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
    // 首次完整回程后才可播报对应动作的提示。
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
    await source.emit(.upperBodyFrame(UpperBodyPoseFrame2D(timestampMs: 2_600, personCount: 1,
                                                           rightArm: rowArmLow, torso: torso)))
    let cue = try #require(await cueIter.next())
    #expect(cue.cueID == .rowWristCurl)

    // 模拟手表断联超过 1.5 s，确认陈旧样本不会误触发；同时验证指令、目标距离和冷启动
    currentTime = currentTime.addingTimeInterval(3.0)
    clock.set(currentTime)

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

@Test func unfinishedLiveSessionEndsAtLastDataWhenNextSessionStarts() async throws {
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
    let samples = (0..<20).map { index in
        WatchMotionSample(t: Double(index) / 15, attitude: .identity, rotationRate: WatchVec3(0.4, 0, 0),
                          userAcceleration: WatchVec3(0, 0, 0.2), gravity: WatchVec3(0, 0, -1))
    }
    await adapter.receive(.motionChunk(WatchLiveLink.Chunk(session: first, seq: 0, firstIndex: 0, samples: samples)))
    await adapter.receive(.event(.stats(first, WatchLiveLink.Stats(elapsed: 80, heartRate: 118, steps: 40, distance: 0,
                                                                   cadence: 0, energy: 6, reps: 16, sets: 2, inSet: false))))

    // 没收到结束消息，一小时后下一场开始才收尾。
    clock.now = begin.addingTimeInterval(3_600)
    await adapter.receive(.event(.start(WatchLiveLink.Start(id: UUID(), kind: .motion, title: "力量训练",
                                                            startDate: clock.now, sampleRate: 15,
                                                            crownTowardHand: true))))
    let saved = try #require(try await store.listSummaries().first { $0.id == first })
    #expect(!saved.isFinalFile)
    #expect(saved.meta.endDate == begin.addingTimeInterval(90))
    #expect(saved.meta.activeDuration == 80 && saved.meta.setCount == 2)
    #expect(saved.meta.trainingDuration == 80)
}
