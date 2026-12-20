import Foundation
import HealthKit
import os
import TrainingCore
import WatchConnectivity

// MARK: - Injectable Transport & Launcher Protocols

/// 来自 `PhoneWatchTransport` 的异步传输与生命周期事件。
enum PhoneWatchTransportEvent: Sendable {
    case activationCompleted(activated: Bool, errorDescription: String?)
    case watchStateChanged
    case reachabilityChanged(Bool)
    case receivedUserInfo([String: Data])
    case receivedSegmentData(Data)
    case receivedAuxiliaryFile(url: URL, kind: String, sessionID: UUID?)
    case receivedApplicationContext([String: Data])
    case receivedMessage([String: Data], reply: (@Sendable ([String: Data]) -> Void)?)
    case receivedMessageData(Data)
    case finishedUserInfoTransfer(eventID: UUID?, errorDescription: String?)
}

/// 可注入的 iPhone 侧 `WCSession` 传输抽象，用于隔离系统框架并支持全链路单元测试。
protocol PhoneWatchTransport: Sendable {
    var isSupported: Bool { get }
    var isActivated: Bool { get }
    var isPaired: Bool { get }
    var isWatchAppInstalled: Bool { get }
    var isReachable: Bool { get }

    func setEventHandler(_ handler: (@Sendable (PhoneWatchTransportEvent) -> Void)?)
    func activate()
    func deactivate()
    func outstandingEventIDs() -> Set<UUID>
    func transferUserInfo(_ userInfo: [String: Data])
    func sendMessage(
        _ message: [String: Data],
        replyHandler: @escaping @Sendable ([String: Data]) -> Void,
        errorHandler: @escaping @Sendable (any Error) -> Void
    )
    func latestReceivedApplicationContext() -> [String: Data]
}

/// 可注入的 iPhone 侧手表冷启动抽象，封装 `HKHealthStore.startWatchApp(with:)`。
protocol WatchAppLaunching: Sendable {
    func launchStrengthWorkout() async throws(TrainingFailure)
    func launchWorkout(kind: WorkoutActivityKind) async throws(TrainingFailure)
}

extension WatchAppLaunching {
    func launchStrengthWorkout() async throws(TrainingFailure) {
        try await launchWorkout(kind: .strength)
    }

    func launchWorkout(kind: WorkoutActivityKind) async throws(TrainingFailure) {
        switch kind {
        case .strength:
            try await launchStrengthWorkout()
        case .walking, .running:
            throw .unavailable
        }
    }
}

// MARK: - System Implementations

/// 用于从 `transferUserInfo` 原始字节中轻量提取 `eventID`，辅助在途去重与完成回调归属。
private struct OutgoingEventIDProbe: Decodable {
    let eventID: UUID
}

/// 保证 WatchConnectivity `replyHandler` 在并发回调下至多执行一次的线程安全包装。
private final class OnceRawReplyHandler: @unchecked Sendable {
    private let lock = NSLock()
    private var handler: (([String: Any]) -> Void)?

    init(_ raw: @escaping ([String: Any]) -> Void) {
        self.handler = raw
    }

    func send(_ payload: [String: Data]) {
        lock.lock()
        let callback = handler
        handler = nil
        lock.unlock()
        guard let callback else { return }
        var raw: [String: Any] = [:]
        raw.reserveCapacity(payload.count)
        for (key, value) in payload {
            raw[key] = value
        }
        callback(raw)
    }
}

/// 真实的 iOS `WCSession` 传输封装。
final class SystemPhoneWatchTransport: NSObject, WCSessionDelegate, PhoneWatchTransport, @unchecked Sendable {
    struct PersistedAuxiliaryFile: Sendable, Equatable {
        let url: URL
        let kind: String
        let sessionID: UUID?
    }

    private let eventHandler = OSAllocatedUnfairLock<(@Sendable (PhoneWatchTransportEvent) -> Void)?>(initialState: nil)
    private let receivedFilesFolder: URL
    private let liveLink: SystemWatchLiveLinkTransport?

    init(
        liveLink: SystemWatchLiveLinkTransport? = nil,
        receivedFilesFolder: URL = URL.applicationSupportDirectory
                .appending(path: "training", directoryHint: .isDirectory)
                .appending(path: "received", directoryHint: .isDirectory)
    ) {
        self.liveLink = liveLink
        self.receivedFilesFolder = receivedFilesFolder
        super.init()
    }

    var isSupported: Bool {
        WCSession.isSupported()
    }

    var isActivated: Bool {
        guard WCSession.isSupported() else { return false }
        return WCSession.default.activationState == .activated
    }

    var isPaired: Bool {
        guard WCSession.isSupported() else { return false }
        let session = WCSession.default
        return session.activationState == .activated && session.isPaired
    }

    var isWatchAppInstalled: Bool {
        guard WCSession.isSupported() else { return false }
        let session = WCSession.default
        return session.activationState == .activated && session.isWatchAppInstalled
    }

    var isReachable: Bool {
        guard WCSession.isSupported() else { return false }
        let session = WCSession.default
        return session.activationState == .activated && session.isReachable
    }

    func setEventHandler(_ handler: (@Sendable (PhoneWatchTransportEvent) -> Void)?) {
        eventHandler.withLock { $0 = handler }
    }

    func activate() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    func deactivate() {
        setEventHandler(nil)
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        if session.delegate === self { session.delegate = nil }
    }

    func outstandingEventIDs() -> Set<UUID> {
        guard WCSession.isSupported() else { return [] }
        let session = WCSession.default
        guard session.activationState == .activated else { return [] }
        var ids = Set<UUID>()
        for transfer in session.outstandingUserInfoTransfers {
            if let eventID = Self.extractEventID(from: transfer.userInfo) {
                ids.insert(eventID)
            }
        }
        return ids
    }

    func transferUserInfo(_ userInfo: [String: Data]) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        var raw: [String: Any] = [:]
        raw.reserveCapacity(userInfo.count)
        for (key, value) in userInfo {
            raw[key] = value
        }
        session.transferUserInfo(raw)
    }

    func sendMessage(
        _ message: [String: Data],
        replyHandler: @escaping @Sendable ([String: Data]) -> Void,
        errorHandler: @escaping @Sendable (any Error) -> Void
    ) {
        guard WCSession.isSupported() else {
            errorHandler(TrainingFailure.unavailable)
            return
        }
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable else {
            errorHandler(TrainingFailure.unavailable)
            return
        }
        var raw: [String: Any] = [:]
        raw.reserveCapacity(message.count)
        for (key, value) in message {
            raw[key] = value
        }
        session.sendMessage(
            raw,
            replyHandler: { rawReply in
                let converted = Self.extractDataDictionary(rawReply)
                replyHandler(converted)
            },
            errorHandler: { error in
                errorHandler(error)
            }
        )
    }

    func latestReceivedApplicationContext() -> [String: Data] {
        guard WCSession.isSupported() else { return [:] }
        let session = WCSession.default
        guard session.activationState == .activated else { return [:] }
        return Self.extractDataDictionary(session.receivedApplicationContext)
    }

    // MARK: - WCSessionDelegate

    func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: (any Error)?
    ) {
        liveLink?.notifyStateChange()
        emit(.activationCompleted(
            activated: activationState == .activated,
            errorDescription: error?.localizedDescription
        ))
    }

    func sessionDidBecomeInactive(_ session: WCSession) {
        liveLink?.notifyStateChange()
        emit(.watchStateChanged)
    }

    func sessionDidDeactivate(_ session: WCSession) {
        // 切换配对 Apple Watch 后按 Apple 规范重新激活默认会话。
        guard session.delegate === self else { return }
        session.activate()
        liveLink?.notifyStateChange()
        emit(.watchStateChanged)
    }

    func sessionWatchStateDidChange(_ session: WCSession) {
        liveLink?.notifyStateChange()
        emit(.watchStateChanged)
    }

    func sessionReachabilityDidChange(_ session: WCSession) {
        liveLink?.notifyStateChange()
        emit(.reachabilityChanged(session.isReachable))
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        if let liveLink, Self.isLiveLink(userInfo) {
            liveLink.session(session, didReceiveUserInfo: userInfo)
            return
        }
        for event in Self.routeReceivedUserInfo(userInfo) {
            emit(event)
        }
    }

    func session(_ session: WCSession, didReceive file: WCSessionFile) {
        if let liveLink, file.metadata?["meta"] is String {
            liveLink.session(session, didReceive: file)
            return
        }
        // 必须在 delegate 返回前同步移出临时目录，系统在回调结束后会立即删除 file.fileURL。
        guard let persisted = Self.persistReceivedAuxiliaryFile(
            from: file.fileURL,
            metadata: file.metadata,
            into: receivedFilesFolder
        ) else {
            return
        }
        emit(.receivedAuxiliaryFile(
            url: persisted.url,
            kind: persisted.kind,
            sessionID: persisted.sessionID
        ))
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        emit(.receivedApplicationContext(Self.extractDataDictionary(applicationContext)))
    }

    static func isLiveLink(_ message: [String: Any]) -> Bool {
        guard let kind = message["kind"] as? String else { return false }
        return ["lsStart", "lsStat", "lsRoute", "lsEnd", "live"].contains(kind)
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        if let liveLink, Self.isLiveLink(message) {
            liveLink.session(session, didReceiveMessage: message)
            return
        }
        emit(.receivedMessage(Self.extractDataDictionary(message), reply: nil))
    }

    func session(
        _ session: WCSession,
        didReceiveMessage message: [String: Any],
        replyHandler: @escaping ([String: Any]) -> Void
    ) {
        if let liveLink, Self.isLiveLink(message) {
            liveLink.session(session, didReceiveMessage: message, replyHandler: replyHandler)
            return
        }
        let onceReply = OnceRawReplyHandler(replyHandler)
        emit(.receivedMessage(Self.extractDataDictionary(message), reply: { response in
            onceReply.send(response)
        }))
    }

    func session(_ session: WCSession, didReceiveMessageData messageData: Data) {
        if let liveLink, messageData.starts(with: "LSC1".utf8) {
            liveLink.session(session, didReceiveMessageData: messageData)
            return
        }
        emit(.receivedMessageData(messageData))
    }

    func session(
        _ session: WCSession,
        didReceiveMessageData messageData: Data,
        replyHandler: @escaping (Data) -> Void
    ) {
        // 立即回空 Data，避免阻塞表端实时遥测在途背压计数。
        replyHandler(Data())
        self.session(session, didReceiveMessageData: messageData)
    }

    func session(
        _ session: WCSession,
        didFinish userInfoTransfer: WCSessionUserInfoTransfer,
        error: (any Error)?
    ) {
        let eventID = Self.extractEventID(from: userInfoTransfer.userInfo)
        emit(.finishedUserInfoTransfer(eventID: eventID, errorDescription: error?.localizedDescription))
    }

    private func emit(_ event: PhoneWatchTransportEvent) {
        let handler = eventHandler.withLock { $0 }
        handler?(event)
    }

    static func routeReceivedUserInfo(_ userInfo: [String: Any]) -> [PhoneWatchTransportEvent] {
        let dataDict = extractDataDictionary(userInfo)
        var events: [PhoneWatchTransportEvent] = []
        if let eventData = dataDict[ConnectivityKeys.eventUserInfoKey] {
            events.append(.receivedUserInfo([ConnectivityKeys.eventUserInfoKey: eventData]))
        }
        if let segmentData = dataDict[ConnectivityKeys.segmentUserInfoKey] {
            events.append(.receivedSegmentData(segmentData))
        }
        return events
    }

    /// 将 WatchConnectivity `didReceive file:` 临时文件同步移入受保护且排除备份的 `received/` 目录。
    static func persistReceivedAuxiliaryFile(
        from sourceURL: URL,
        metadata: [String: Any]?,
        into destinationFolder: URL,
        fileManager: FileManager = .default
    ) -> PersistedAuxiliaryFile? {
        guard let rawKind = metadata?[ConnectivityKeys.fileKindKey] as? String else {
            return nil
        }
        let normalizedKind = rawKind.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let fileExtension: String
        switch normalizedKind {
        case ConnectivityKeys.routeFileKind:
            fileExtension = "lwr1"
        case ConnectivityKeys.mtraceFileKind:
            fileExtension = "mtrace.jsonl"
        default:
            return nil
        }

        let sessionID: UUID?
        if let rawSessionID = metadata?[ConnectivityKeys.fileSessionIDKey] as? String {
            sessionID = UUID(uuidString: rawSessionID.trimmingCharacters(in: .whitespacesAndNewlines))
        } else {
            sessionID = nil
        }

        let sessionToken = sessionID?.uuidString ?? "unscoped"
        let fileName = "\(normalizedKind)-\(sessionToken)-\(UUID().uuidString).\(fileExtension)"
        let destinationURL = destinationFolder.appending(path: fileName)

        do {
            try fileManager.createDirectory(
                at: destinationFolder,
                withIntermediateDirectories: true,
                attributes: [.protectionKey: FileProtectionType.completeUnlessOpen]
            )
            try applyProtectionAndBackupExclusion(to: destinationFolder, fileManager: fileManager)

            do {
                try fileManager.moveItem(at: sourceURL, to: destinationURL)
            } catch {
                try fileManager.copyItem(at: sourceURL, to: destinationURL)
            }

            do {
                try applyProtectionAndBackupExclusion(to: destinationURL, fileManager: fileManager)
            } catch {
                try? fileManager.removeItem(at: destinationURL)
                return nil
            }

            return PersistedAuxiliaryFile(
                url: destinationURL,
                kind: normalizedKind,
                sessionID: sessionID
            )
        } catch {
            if fileManager.fileExists(atPath: destinationURL.path) {
                try? fileManager.removeItem(at: destinationURL)
            }
            return nil
        }
    }

    private static func applyProtectionAndBackupExclusion(
        to url: URL,
        fileManager: FileManager
    ) throws {
        try fileManager.setAttributes(
            [.protectionKey: FileProtectionType.completeUnlessOpen],
            ofItemAtPath: url.path
        )
        var target = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try target.setResourceValues(values)
    }

    private static func extractDataDictionary(_ raw: [String: Any]) -> [String: Data] {
        var result: [String: Data] = [:]
        result.reserveCapacity(raw.count)
        for (key, value) in raw {
            if let data = value as? Data {
                result[key] = data
            }
        }
        return result
    }

    private static func extractEventID(from userInfo: [String: Any]) -> UUID? {
        guard let rawData = userInfo[ConnectivityKeys.eventUserInfoKey] as? Data else {
            return nil
        }
        return try? JSONDecoder().decode(OutgoingEventIDProbe.self, from: rawData).eventID
    }
}

/// 通过 HealthKit 在配对 Apple Watch 上冷启动力量、步行或跑步训练会话。
final class HealthKitWatchAppLauncher: WatchAppLaunching, @unchecked Sendable {
    private let storeLock = OSAllocatedUnfairLock<HKHealthStore?>(initialState: nil)

    static func workoutConfiguration(for kind: WorkoutActivityKind) -> HKWorkoutConfiguration {
        let configuration = HKWorkoutConfiguration()
        switch kind {
        case .strength:
            configuration.activityType = .traditionalStrengthTraining
            configuration.locationType = .indoor
        case .walking:
            configuration.activityType = .walking
            configuration.locationType = .outdoor
        case .running:
            configuration.activityType = .running
            configuration.locationType = .outdoor
        }
        return configuration
    }

    func launchStrengthWorkout() async throws(TrainingFailure) {
        try await launchWorkout(kind: .strength)
    }

    func launchWorkout(kind: WorkoutActivityKind) async throws(TrainingFailure) {
        guard HKHealthStore.isHealthDataAvailable() else {
            throw .unavailable
        }
        let store = resolveHealthStore()
        let configuration = Self.workoutConfiguration(for: kind)
        do {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                store.startWatchApp(with: configuration) { success, error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else if success {
                        continuation.resume()
                    } else {
                        continuation.resume(throwing: TrainingFailure.unavailable)
                    }
                }
            }
        } catch {
            throw Self.mapError(error)
        }
    }

    private func resolveHealthStore() -> HKHealthStore {
        storeLock.withLock { existing in
            if let existing {
                return existing
            }
            let created = HKHealthStore()
            existing = created
            return created
        }
    }

    static func mapError(_ error: any Error) -> TrainingFailure {
        if let failure = error as? TrainingFailure {
            return failure
        }
        if let hkError = error as? HKError {
            switch hkError.code {
            case .errorAuthorizationDenied,
                 .errorAuthorizationNotDetermined,
                 .errorRequiredAuthorizationDenied:
                return .denied
            case .errorHealthDataUnavailable,
                 .errorHealthDataRestricted,
                 .errorDatabaseInaccessible,
                 .errorNoData:
                return .unavailable
            default:
                return .interrupted
            }
        }
        if let wcError = error as? WCError {
            switch wcError.code {
            case .sessionNotSupported,
                 .deviceNotPaired,
                 .watchAppNotInstalled,
                 .notReachable:
                return .unavailable
            default:
                return .interrupted
            }
        }
        return .interrupted
    }
}

// MARK: - Timeout-Safe One-Shot RPC Gate

/// 防止 `sendMessage` 超时取消时 `withCheckedThrowingContinuation` 泄漏或双次恢复。
private final class OneShotMessageReplyGate: @unchecked Sendable {
    private struct State {
        var continuation: CheckedContinuation<[String: Data], any Error>?
        var pendingResult: Result<[String: Data], any Error>?
        var completed = false
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    func install(_ continuation: CheckedContinuation<[String: Data], any Error>) {
        let immediate: Result<[String: Data], any Error>? = state.withLock { current in
            if let pending = current.pendingResult {
                current.pendingResult = nil
                current.completed = true
                return pending
            }
            if current.completed {
                return .failure(TrainingFailure.interrupted)
            }
            current.continuation = continuation
            return nil
        }
        if let immediate {
            continuation.resume(with: immediate)
        }
    }

    func resume(with result: Result<[String: Data], any Error>) {
        let continuation: CheckedContinuation<[String: Data], any Error>? = state.withLock { current in
            guard !current.completed else { return nil }
            current.completed = true
            if let installed = current.continuation {
                current.continuation = nil
                return installed
            }
            current.pendingResult = result
            return nil
        }
        continuation?.resume(with: result)
    }
}

// MARK: - PhoneConnectivityAdapter

/// iPhone 侧双平面 WatchConnectivity 适配器：
/// - Plane 1 (`transferUserInfo["lymmaEvent"]`)：持久化出站队列、在途合并、退避重试、显式会话校验与回执确认。
/// - Plane 2 (`startWatchApp` / `updateApplicationContext` / `sendMessage` 5 s 超时 / 前台门控 50 Hz `LWM1` 遥测)。
actor PhoneConnectivityAdapter: PhoneWatchConnectivity {
    private let journal: LocalJournal?
    private let sessionIssued: Date
    private var closed = false

    private let outboxStore: PhoneOutboxStore
    private let transport: any PhoneWatchTransport
    private let launcher: any WatchAppLaunching
    private let clock: @Sendable () -> Date

    private struct ForegroundGateState: Sendable {
        var isActive = false
        var generation: UInt64 = 0
    }

    /// 供 `transport` 回调同步读取的前台门控开关：后台时直接丢弃 50 Hz 遥测包，避免创建 `Task` 与解码开销。
    private let foregroundGate = OSAllocatedUnfairLock(initialState: ForegroundGateState())

    private var outbox = PhoneSyncOutbox()
    private var storeDamaged = false
    private var requiresUpgrade = false
    private var pendingWatchProposal: SessionHandshake?
    private var pendingOutgoingProposalSessionID: UUID?
    private var watchMirror: WatchContextSnapshot?
    private var lastErrorMessage: String?
    private var telemetryRingBuffer = WristTelemetryRingBuffer()
    private var estimatedClockOffsetMsValue: Int64?

    private static let maxRetainedCandidateSegments = 100
    private static let maxRetainedAuxiliaryFiles = 100

    private var candidateSegments: [MotionSegmentSummary] = []
    private var seenCandidateSegmentEventIDs: Set<UUID> = []
    private var receivedRouteFiles: [URL] = []
    private var receivedMTraceFiles: [URL] = []

    private var activationTask: Task<Void, Never>?
    private var controlEventContinuation: AsyncStream<PhoneWatchTransportEvent>.Continuation?
    private var telemetryEventContinuation: AsyncStream<Data>.Continuation?
    private var controlLoopTask: Task<Void, Never>?
    private var telemetryLoopTask: Task<Void, Never>?
    private var retryTask: Task<Void, Never>?
    private var scheduledRetryAt: Date?

    private var stateObservers: [UUID: AsyncStream<PhoneLinkSnapshot>.Continuation] = [:]
    private var telemetryObservers: [UUID: AsyncStream<WristTelemetryPacket>.Continuation] = [:]
    private var lastPublishedSnapshot: PhoneLinkSnapshot?

    private var outboxLockHeld = false
    private var outboxLockWaiters: [CheckedContinuation<Void, Never>] = []

    init(
        outboxStore: PhoneOutboxStore = PhoneOutboxStore(),
        transport: any PhoneWatchTransport = SystemPhoneWatchTransport(),
        launcher: any WatchAppLaunching = HealthKitWatchAppLauncher(),
        clock: @escaping @Sendable () -> Date = Date.init,
        journal: LocalJournal? = nil,
        sessionIssued: Date = .distantPast
    ) {
        self.sessionIssued = sessionIssued
        self.journal = journal
        self.outboxStore = outboxStore
        self.transport = transport
        self.launcher = launcher
        self.clock = clock
    }

    deinit {
        controlEventContinuation?.finish()
        telemetryEventContinuation?.finish()
        controlLoopTask?.cancel()
        telemetryLoopTask?.cancel()
        retryTask?.cancel()
    }

    // MARK: - Lifecycle & Streams

    /// 退出后此实例不可复用。加载日记期间退出也不能重新抢占新会话的委托。
    func shutdown() {
        guard !closed else { return }
        closed = true
        updateForegroundGateImmediately(false)
        activationTask?.cancel()
        transport.deactivate()
        cancelRetryTask()
        controlEventContinuation?.finish()
        telemetryEventContinuation?.finish()
        controlLoopTask?.cancel()
        telemetryLoopTask?.cancel()
        for observer in stateObservers.values { observer.finish() }
        for observer in telemetryObservers.values { observer.finish() }
    }

    func activate() async {
        guard !closed else { return }
        if let existing = activationTask {
            await existing.value
            return
        }
        let task = Task {
            await self.performActivation()
        }
        activationTask = task
        await task.value
    }

    func stateStream() async -> AsyncStream<PhoneLinkSnapshot> {
        let id = UUID()
        let initial = currentSnapshot()
        return AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            stateObservers[id] = continuation
            continuation.yield(initial)
            continuation.onTermination = { [weak self] _ in
                Task { await self?.removeStateObserver(id) }
            }
        }
    }

    func telemetryStream() async -> AsyncStream<WristTelemetryPacket> {
        let id = UUID()
        return AsyncStream(bufferingPolicy: .bufferingNewest(10)) { continuation in
            telemetryObservers[id] = continuation
            continuation.onTermination = { [weak self] _ in
                Task { await self?.removeTelemetryObserver(id) }
            }
        }
    }

    @discardableResult
    nonisolated func updateForegroundGateImmediately(_ active: Bool) -> UInt64 {
        foregroundGate.withLock { state in
            state.generation &+= 1
            state.isActive = active
            return state.generation
        }
    }

    func setForegroundActive(_ active: Bool) async {
        foregroundGate.withLock { state in
            state.generation &+= 1
            state.isActive = active
        }
    }

    func setForegroundActive(_ active: Bool, generation: UInt64) async {
        foregroundGate.withLock { state in
            guard generation >= state.generation else { return }
            state.generation = generation
            state.isActive = active
        }
    }

    /// 供内部诊断与测试查询当前显式握手估算的时钟偏差（毫秒）。
    func clockOffsetMs() -> Int64? {
        estimatedClockOffsetMsValue
    }

    /// 供内部诊断与测试查询当前是否存在挂起的退避重试定时器。
    func hasScheduledRetryTask() -> Bool {
        retryTask != nil
    }

    /// 供内部诊断与测试读取当前快照。
    func currentLinkSnapshot() -> PhoneLinkSnapshot {
        currentSnapshot()
    }

    // MARK: - Plane 2: Launch, Explicit Handshake & 5 s Timeout RPC

    func launchWatchStrengthWorkout() async throws(TrainingFailure) {
        try await launchWatchWorkout(kind: .strength)
    }

    func launchWatchWorkout(kind: WorkoutActivityKind) async throws(TrainingFailure) {
        guard !closed else { throw .interrupted }
        guard transport.isSupported, transport.isActivated, transport.isPaired, transport.isWatchAppInstalled else {
            // 配对与安装状态由联动页实时展示，避免把尚未激活写成持续的安装错误。
            publishSnapshot()
            throw .unavailable
        }
        do {
            try await launcher.launchWorkout(kind: kind)
            lastErrorMessage = nil
            publishSnapshot()
        } catch {
            lastErrorMessage = Self.errorMessage(for: error)
            publishSnapshot()
            throw error
        }
    }

    @discardableResult
    func proposeSessionLink(_ sessionID: UUID) async throws(TrainingFailure) -> WatchControlReply {
        guard !storeDamaged else {
            throw .damagedStore
        }
        if outbox.isBacklogged && outbox.linkedSessionID != sessionID {
            lastErrorMessage = "待同步事件已达积压预警线，请等待同步完成后再关联新会话。"
            publishSnapshot()
            throw .unavailable
        }

        let now = clock()
        let handshake = SessionHandshake(
            protocolVersion: 1,
            sessionID: sessionID,
            initiator: .phone,
            activityType: "traditionalStrengthTraining",
            issuedAtUTC: now,
            senderClockUnixMs: Self.unixMilliseconds(for: now)
        )

        pendingOutgoingProposalSessionID = sessionID
        do {
            let reply = try await sendWatchCommand(.proposeLink(handshake), timeoutSeconds: 5.0)
            estimatedClockOffsetMsValue = Self.unixMilliseconds(for: clock()) - reply.repliedAtUnixMs

            if reply.ok {
                if reply.linkedSessionID == sessionID {
                    if pendingOutgoingProposalSessionID == sessionID {
                        pendingOutgoingProposalSessionID = nil
                    }
                    try await commitLinkedSession(sessionID)
                    await pumpOutbox()
                } else {
                    // 手表已挂起确认请求，保留 pendingOutgoingProposalSessionID 供后续 .confirmLink 校验。
                    lastErrorMessage = nil
                    publishSnapshot()
                }
            } else {
                if pendingOutgoingProposalSessionID == sessionID {
                    pendingOutgoingProposalSessionID = nil
                }
                if reply.errorCode == "unsupportedVersion" {
                    requiresUpgrade = true
                }
                lastErrorMessage = Self.messageForReplyError(reply.errorCode)
                publishSnapshot()
            }
            return reply
        } catch {
            if pendingOutgoingProposalSessionID == sessionID {
                pendingOutgoingProposalSessionID = nil
            }
            throw error
        }
    }

    @discardableResult
    func confirmWatchProposal(_ handshake: SessionHandshake) async throws(TrainingFailure) -> WatchControlReply {
        guard !storeDamaged else {
            throw .damagedStore
        }
        guard handshake.protocolVersion == 1 else {
            requiresUpgrade = true
            lastErrorMessage = "手表端协议版本较新，请升级 iPhone 端应用后再关联。"
            publishSnapshot()
            throw .unavailable
        }
        if outbox.isBacklogged && outbox.linkedSessionID != handshake.sessionID {
            lastErrorMessage = "待同步事件已达积压预警线，请等待同步完成后再关联新会话。"
            publishSnapshot()
            throw .unavailable
        }

        let now = clock()
        let nowUnixMs = Self.unixMilliseconds(for: now)
        estimatedClockOffsetMsValue = handshake.estimatedClockOffsetMs(receiverUnixMs: nowUnixMs)

        let confirmationHandshake = SessionHandshake(
            protocolVersion: 1,
            sessionID: handshake.sessionID,
            initiator: .phone,
            activityType: handshake.activityType,
            issuedAtUTC: now,
            senderClockUnixMs: nowUnixMs
        )

        let reply = try await sendWatchCommand(.confirmLink(confirmationHandshake), timeoutSeconds: 5.0)
        if reply.ok {
            try await commitLinkedSession(handshake.sessionID)
            await pumpOutbox()
        } else {
            if reply.errorCode == "unsupportedVersion" {
                requiresUpgrade = true
            }
            lastErrorMessage = Self.messageForReplyError(reply.errorCode)
            publishSnapshot()
        }
        return reply
    }

    func unlinkSession() async {
        let previousSession = outbox.linkedSessionID
        if previousSession != nil {
            await withNonThrowingOutboxLock {
                var candidate = self.outbox
                candidate.unlinkSession()
                if !self.storeDamaged {
                    do {
                        try await self.persistOutbox(candidate)
                    } catch let failure as TrainingFailure {
                        self.lastErrorMessage = Self.errorMessage(for: failure)
                    } catch {
                        self.lastErrorMessage = Self.errorMessage(for: .saveFailed)
                    }
                }
                self.outbox = candidate
            }
        }
        pendingWatchProposal = nil
        pendingOutgoingProposalSessionID = nil
        estimatedClockOffsetMsValue = nil
        cancelRetryTask()
        telemetryRingBuffer.reset(expectedSessionID: nil)
        publishSnapshot()

        if let previousSession, transport.isSupported, transport.isReachable {
            Task { [weak self] in
                await self?.sendBestEffortUnlink(sessionID: previousSession)
            }
        }
    }

    func sendWatchCommand(
        _ command: WatchControlCommand,
        timeoutSeconds: TimeInterval
    ) async throws(TrainingFailure) -> WatchControlReply {
        guard timeoutSeconds > 0, timeoutSeconds.isFinite else {
            throw .invalidInput
        }
        guard transport.isSupported, transport.isReachable else {
            lastErrorMessage = "Apple Watch 当前不可达，无法发送即时控制指令。"
            publishSnapshot()
            throw .unavailable
        }

        let encoded: Data
        do {
            encoded = try command.encoded()
        } catch {
            throw .invalidInput
        }

        let replyDict: [String: Data]
        do {
            replyDict = try await sendMessageWithTimeout(
                [ConnectivityKeys.controlMessageKey: encoded],
                timeoutSeconds: timeoutSeconds
            )
        } catch {
            lastErrorMessage = Self.errorMessage(for: error)
            publishSnapshot()
            throw error
        }

        guard let replyData = replyDict[ConnectivityKeys.controlMessageKey],
              let reply = try? WatchControlReply.decode(replyData) else {
            lastErrorMessage = "手表应答格式异常。"
            publishSnapshot()
            throw .interrupted
        }

        guard reply.schema == 1 else {
            requiresUpgrade = true
            lastErrorMessage = "手表端协议版本较新，请升级 iPhone 端应用。"
            publishSnapshot()
            throw .unavailable
        }

        return reply
    }

    // MARK: - Plane 1: Reliable Outbox

    func enqueueSetConfirmed(
        _ savedSet: SavedSet,
        sessionID: UUID,
        elapsedMs: Int64
    ) async throws(TrainingFailure) {
        guard savedSet.draft.sessionID == nil || savedSet.draft.sessionID == sessionID else {
            throw .invalidInput
        }

        if journal != nil {
            guard outbox.linkedSessionID == sessionID else { throw .invalidInput }
            try await recoverJournalEvents()
            await pumpOutbox()
            return
        }

        try await withOutboxLock {
            guard !self.storeDamaged else {
                throw TrainingFailure.damagedStore
            }
            var candidate = self.outbox
            do {
                _ = try candidate.enqueueSetConfirmed(
                    setID: savedSet.draft.setID,
                    revision: savedSet.revision,
                    exerciseID: savedSet.draft.exerciseID,
                    exerciseVersion: savedSet.draft.exerciseVersion,
                    confirmedReps: savedSet.confirmedReps,
                    restUntilUTC: savedSet.restUntil,
                    sessionID: sessionID,
                    elapsedMs: elapsedMs,
                    recordedAtUTC: self.clock()
                )
            } catch let failure as TrainingFailure {
                throw failure
            } catch {
                throw TrainingFailure.invalidInput
            }
            try await self.persistOutbox(candidate)
            self.outbox = candidate
            self.lastErrorMessage = nil
            self.publishSnapshot()
        }

        await pumpOutbox()
    }

    func enqueueSetDeleted(
        setID: UUID,
        revision: Int,
        sessionID: UUID,
        elapsedMs: Int64
    ) async throws(TrainingFailure) {
        if journal != nil {
            guard outbox.linkedSessionID == sessionID else { throw .invalidInput }
            try await recoverJournalEvents()
            await pumpOutbox()
            return
        }

        try await withOutboxLock {
            guard !self.storeDamaged else {
                throw TrainingFailure.damagedStore
            }
            var candidate = self.outbox
            do {
                _ = try candidate.enqueueSetDeleted(
                    setID: setID,
                    revision: revision,
                    sessionID: sessionID,
                    elapsedMs: elapsedMs,
                    recordedAtUTC: self.clock()
                )
            } catch let failure as TrainingFailure {
                throw failure
            } catch {
                throw TrainingFailure.invalidInput
            }
            try await self.persistOutbox(candidate)
            self.outbox = candidate
            self.lastErrorMessage = nil
            self.publishSnapshot()
        }

        await pumpOutbox()
    }

    /// 日记原子写入是唯一来源。队列只补记同一 ID 的传输状态，重开与 UI 重试共用此路径。
    private func recoverJournalEvents() async throws(TrainingFailure) {
        guard let journal else { return }
        try await withOutboxLock {
            guard !self.storeDamaged else { throw TrainingFailure.damagedStore }
            guard let sessionID = self.outbox.linkedSessionID else { return }
            let events = try await journal.pendingSyncEvents(for: sessionID)
            var candidate = self.outbox
            for event in events where candidate.pending[event.eventID] == nil {
                switch event.kind {
                case .setConfirmed:
                    guard let exerciseID = event.exerciseID, let version = event.exerciseVersion,
                          let reps = event.confirmedReps else { throw TrainingFailure.damagedStore }
                    try candidate.enqueueSetConfirmed(
                        eventID: event.eventID, setID: event.setID, revision: event.revision,
                        exerciseID: exerciseID, exerciseVersion: version, confirmedReps: reps,
                        restUntilUTC: event.restUntilUTC, sessionID: sessionID,
                        elapsedMs: event.elapsedMs, recordedAtUTC: event.recordedAtUTC)
                case .setDeleted:
                    try candidate.enqueueSetDeleted(
                        eventID: event.eventID, setID: event.setID, revision: event.revision,
                        sessionID: sessionID, elapsedMs: event.elapsedMs, recordedAtUTC: event.recordedAtUTC)
                }
            }
            guard candidate.pending.count != self.outbox.pending.count else { return }
            try await self.persistOutbox(candidate)
            self.outbox = candidate
            self.publishSnapshot()
        }
    }

    /// 按 `maxInFlight` 与系统 `outstandingEventIDs` 合并派发到期出站事件。
    func pumpOutbox() async {
        guard !closed, transport.isSupported,
              transport.isActivated,
              transport.isPaired,
              transport.isWatchAppInstalled,
              !storeDamaged else { return }

        var dispatched: [PhoneSyncOutbox.PendingSyncEvent] = []
        await withNonThrowingOutboxLock {
            let now = self.clock()
            let outstanding = self.transport.outstandingEventIDs()
            let batch = self.outbox.nextBatchToDispatch(now: now, outstandingEventIDs: outstanding)
            guard !batch.isEmpty else {
                self.scheduleNextRetryIfNeeded(now: now)
                return
            }
            for item in batch {
                self.outbox.markDispatched(item.envelope.eventID)
            }
            // 持久化最新重试计数；磁盘副本清空瞬时 inFlight，冷启动由系统 outstanding 队列重建在途状态。
            try? await self.persistOutbox(self.outbox)
            dispatched = batch
            self.publishSnapshot()
            self.scheduleNextRetryIfNeeded(now: now)
        }

        guard !closed else { return }
        for item in dispatched {
            transport.transferUserInfo([ConnectivityKeys.eventUserInfoKey: item.rawData])
        }
    }

    // MARK: - Internal Activation & Event Loops

    private func performActivation() async {
        // 1. 先加载本地持久化出站队列，再激活 WCSession，消除冷启动后台回执竞态。
        await withNonThrowingOutboxLock {
            do {
                var loaded = try await self.outboxStore.load()
                // 冷启动时清除上一进程遗留的瞬时在途标记，只信任系统 outstandingEventIDs。
                for eventID in Array(loaded.inFlightEventIDs) {
                    loaded.clearInFlight(eventID)
                }
                self.outbox = loaded
                self.storeDamaged = false
            } catch let failure as TrainingFailure {
                self.storeDamaged = (failure == .damagedStore)
                self.lastErrorMessage = Self.errorMessage(for: failure)
            } catch {
                self.storeDamaged = false
                self.lastErrorMessage = Self.errorMessage(for: .saveFailed)
            }
        }

        if let linked = outbox.linkedSessionID {
            telemetryRingBuffer.reset(expectedSessionID: linked)
        }

        do { try await recoverJournalEvents() }
        catch { lastErrorMessage = "本机记录已保留，手表同步待重试。" }

        guard !closed else { return }
        // 2. 启动独立的控制面（FIFO 无损）与遥测面（前台门控有界）事件消费循环。
        startEventLoopsIfNeeded()

        let gate = foregroundGate
        let controlContinuation = controlEventContinuation
        let telemetryContinuation = telemetryEventContinuation
        transport.setEventHandler { event in
            switch event {
            case .receivedMessageData(let data):
                // 关键 CPU 优化：非前台时在回调线程直接丢弃 50 Hz 遥测包，避免唤醒 Actor 与解码。
                guard gate.withLock({ $0.isActive }) else { return }
                telemetryContinuation?.yield(data)
            default:
                controlContinuation?.yield(event)
            }
        }

        // 3. 激活底层传输并水合最新上下文镜像。
        if transport.isSupported {
            transport.activate()
            applyContextMirror(transport.latestReceivedApplicationContext())
        }

        publishSnapshot()
        await pumpOutbox()
    }

    private func startEventLoopsIfNeeded() {
        if controlLoopTask == nil {
            let (stream, continuation) = AsyncStream<PhoneWatchTransportEvent>.makeStream(
                bufferingPolicy: .unbounded
            )
            controlEventContinuation = continuation
            controlLoopTask = Task { [weak self] in
                for await event in stream {
                    guard let self, !Task.isCancelled else { break }
                    await self.handleControlEvent(event)
                }
            }
        }

        if telemetryLoopTask == nil {
            let (stream, continuation) = AsyncStream<Data>.makeStream(
                bufferingPolicy: .bufferingNewest(16)
            )
            telemetryEventContinuation = continuation
            telemetryLoopTask = Task { [weak self] in
                for await data in stream {
                    guard let self, !Task.isCancelled else { break }
                    await self.handleReceivedMessageData(data)
                }
            }
        }
    }

    private func handleControlEvent(_ event: PhoneWatchTransportEvent) async {
        guard !closed else { return }
        switch event {
        case .activationCompleted(let activated, let errorDescription):
            if activated {
                applyContextMirror(transport.latestReceivedApplicationContext())
            } else if let errorDescription {
                lastErrorMessage = errorDescription
            }
            publishSnapshot()
            await pumpOutbox()

        case .watchStateChanged:
            publishSnapshot()
            await pumpOutbox()

        case .reachabilityChanged:
            publishSnapshot()
            await pumpOutbox()

        case .receivedUserInfo(let userInfo):
            await handleReceivedUserInfo(userInfo)

        case .receivedSegmentData(let data):
            handleReceivedSegmentData(data)

        case .receivedAuxiliaryFile(let url, let kind, let sessionID):
            handleReceivedAuxiliaryFile(url: url, kind: kind, sessionID: sessionID)

        case .receivedApplicationContext(let context):
            applyContextMirror(context)

        case .receivedMessage(let message, let reply):
            await handleReceivedMessage(message, reply: reply)

        case .receivedMessageData(let data):
            handleReceivedMessageData(data)

        case .finishedUserInfoTransfer(let eventID, let errorDescription):
            await handleFinishedUserInfoTransfer(eventID: eventID, errorDescription: errorDescription)
        }
    }

    private func handleReceivedUserInfo(_ userInfo: [String: Data]) async {
        guard let rawData = userInfo[ConnectivityKeys.eventUserInfoKey] else { return }

        do {
            _ = try SyncEnvelope.decode(rawData, expectedSessionID: nil)
        } catch SyncDecodeError.unsupportedSchema, SyncDecodeError.unsupportedKind {
            requiresUpgrade = true
            lastErrorMessage = "检测到较新版本的同步协议，请升级 iPhone 端应用，本机记录已保留。"
            publishSnapshot()
            return
        } catch {
            // 非法载荷或错误来源：安全忽略，绝不丢弃本机队列。
            return
        }

        var shouldPumpNext = false
        await withNonThrowingOutboxLock {
            guard !self.storeDamaged else { return }
            var candidate = self.outbox
            guard let envelope = try? SyncEnvelope.decode(rawData),
                  case .ack(let ack) = envelope.payload, candidate.applyAck(rawData) else { return }
            do {
                // 若第二次写盘失败，旧队列仍以相同 ID 重试，接收端只补回执。
                try await self.journal?.acknowledgeSyncEvent(eventID: ack.ackedEventID, sessionID: envelope.sessionID)
                try await self.persistOutbox(candidate)
                self.outbox = candidate
                if self.outbox.pending.isEmpty {
                    self.cancelRetryTask()
                } else {
                    shouldPumpNext = true
                }
                self.publishSnapshot()
            } catch let failure as TrainingFailure {
                self.lastErrorMessage = Self.errorMessage(for: failure)
                self.publishSnapshot()
            } catch {
                self.lastErrorMessage = Self.errorMessage(for: .saveFailed)
                self.publishSnapshot()
            }
        }

        if shouldPumpNext {
            await pumpOutbox()
        }
    }

    private func handleFinishedUserInfoTransfer(eventID: UUID?, errorDescription: String?) async {
        guard let eventID else { return }
        var shouldPumpNext = false
        await withNonThrowingOutboxLock {
            let now = self.clock()
            if self.outbox.pending[eventID] != nil {
                // 无论传输失败还是已完成但尚未收到表端持久化回执，均退出在途并应用指数退避，防止 ack 丢失死锁。
                self.outbox.markTransferFailed(eventID, now: now)
                if !self.storeDamaged {
                    try? await self.persistOutbox(self.outbox)
                }
                if let errorDescription {
                    self.lastErrorMessage = errorDescription
                }
                self.scheduleNextRetryIfNeeded(now: now)
                shouldPumpNext = !self.outbox.pending.isEmpty
            } else {
                self.outbox.clearInFlight(eventID)
                shouldPumpNext = !self.outbox.pending.isEmpty
            }
            self.publishSnapshot()
        }
        if shouldPumpNext {
            await pumpOutbox()
        }
    }

    private func handleReceivedMessage(
        _ message: [String: Data],
        reply: (@Sendable ([String: Data]) -> Void)?
    ) async {
        guard let raw = message[ConnectivityKeys.controlMessageKey] else { return }
        guard let command = try? WatchControlCommand.decode(raw) else {
            sendControlReply(
                WatchControlReply(
                    ok: false,
                    sessionID: outbox.linkedSessionID,
                    phaseRaw: watchMirror?.phaseRaw ?? "idle",
                    elapsedMs: watchMirror?.elapsedMs ?? 0,
                    isPaused: watchMirror?.isPaused ?? false,
                    linkedSessionID: outbox.linkedSessionID,
                    errorCode: "invalidPayload",
                    repliedAtUnixMs: Self.unixMilliseconds(for: clock())
                ),
                via: reply
            )
            return
        }

        let now = clock()
        let nowUnixMs = Self.unixMilliseconds(for: now)

        switch command {
        case .proposeLink(let handshake):
            guard handshake.protocolVersion == 1 else {
                requiresUpgrade = true
                lastErrorMessage = "手表端协议版本较新，请升级 iPhone 端应用。"
                publishSnapshot()
                sendControlReply(
                    makeControlReply(ok: false, errorCode: "unsupportedVersion", at: nowUnixMs),
                    via: reply
                )
                return
            }
            // 绝不自动关联：暂存为待用户确认的提议，等待 confirmWatchProposal(_:) 显式确认。
            estimatedClockOffsetMsValue = handshake.estimatedClockOffsetMs(receiverUnixMs: nowUnixMs)
            pendingWatchProposal = handshake
            publishSnapshot()
            sendControlReply(
                makeControlReply(ok: true, errorCode: nil, at: nowUnixMs),
                via: reply
            )

        case .confirmLink(let handshake):
            guard handshake.protocolVersion == 1 else {
                requiresUpgrade = true
                lastErrorMessage = "手表端协议版本较新，请升级 iPhone 端应用。"
                publishSnapshot()
                sendControlReply(
                    makeControlReply(ok: false, errorCode: "unsupportedVersion", at: nowUnixMs),
                    via: reply
                )
                return
            }
            guard handshake.sessionID == pendingOutgoingProposalSessionID
                || handshake.sessionID == outbox.linkedSessionID else {
                sendControlReply(
                    makeControlReply(ok: false, errorCode: "unsolicitedLink", at: nowUnixMs),
                    via: reply
                )
                return
            }
            if storeDamaged {
                sendControlReply(
                    makeControlReply(ok: false, errorCode: "damagedStore", at: nowUnixMs),
                    via: reply
                )
                return
            }
            if outbox.isBacklogged && outbox.linkedSessionID != handshake.sessionID {
                lastErrorMessage = "待同步事件已达积压预警线，暂无法建立新会话关联。"
                publishSnapshot()
                sendControlReply(
                    makeControlReply(ok: false, errorCode: "outboxBacklogged", at: nowUnixMs),
                    via: reply
                )
                return
            }
            estimatedClockOffsetMsValue = handshake.estimatedClockOffsetMs(receiverUnixMs: nowUnixMs)
            do {
                try await commitLinkedSession(handshake.sessionID)
                pendingOutgoingProposalSessionID = nil
                sendControlReply(
                    makeControlReply(ok: true, errorCode: nil, at: nowUnixMs),
                    via: reply
                )
                await pumpOutbox()
            } catch {
                lastErrorMessage = Self.errorMessage(for: error)
                publishSnapshot()
                sendControlReply(
                    makeControlReply(ok: false, errorCode: "saveFailed", at: nowUnixMs),
                    via: reply
                )
            }

        case .unlink(let sessionID):
            if outbox.linkedSessionID == sessionID {
                await withNonThrowingOutboxLock {
                    var candidate = self.outbox
                    candidate.unlinkSession()
                    if !self.storeDamaged {
                        try? await self.persistOutbox(candidate)
                    }
                    self.outbox = candidate
                }
                cancelRetryTask()
                telemetryRingBuffer.reset(expectedSessionID: nil)
                estimatedClockOffsetMsValue = nil
            }
            if pendingWatchProposal?.sessionID == sessionID {
                pendingWatchProposal = nil
            }
            if pendingOutgoingProposalSessionID == sessionID {
                pendingOutgoingProposalSessionID = nil
            }
            publishSnapshot()
            sendControlReply(
                makeControlReply(ok: true, errorCode: nil, at: nowUnixMs),
                via: reply
            )

        case .status:
            sendControlReply(
                makeControlReply(ok: true, errorCode: nil, at: nowUnixMs),
                via: reply
            )

        case .pause, .resume, .end, .skipRest, .extendRest:
            sendControlReply(
                makeControlReply(ok: false, errorCode: "unsupportedDirection", at: nowUnixMs),
                via: reply
            )
        }
    }

    private func applyContextMirror(_ context: [String: Data]) {
        guard let raw = context[ConnectivityKeys.contextMirrorKey] else { return }
        guard let snapshot = try? WatchContextSnapshot.decode(raw) else { return }
        guard snapshot.updatedAtUTC >= sessionIssued else { return }
        guard snapshot.schema == 1 else {
            requiresUpgrade = true
            lastErrorMessage = "手表端状态镜像版本较新，请升级 iPhone 端应用。"
            publishSnapshot()
            return
        }
        watchMirror = snapshot
        publishSnapshot()
    }

    /// 隔离接收表端 `transferUserInfo["lymmaSegment"]` 腕部候选摘要。
    /// 严格只读/复核预览：绝不修改 `PhoneSyncOutbox`、`LocalJournal` 或触发任何写盘副作用。
    private func handleReceivedSegmentData(_ data: Data) {
        guard let summary = try? MotionSegmentSummary.decode(data) else {
            return
        }
        guard summary.recordedAtUTC >= sessionIssued else { return }
        guard seenCandidateSegmentEventIDs.insert(summary.eventID).inserted else {
            return
        }
        candidateSegments.append(summary)
        if candidateSegments.count > Self.maxRetainedCandidateSegments {
            let overflow = candidateSegments.count - Self.maxRetainedCandidateSegments
            for dropped in candidateSegments.prefix(overflow) {
                seenCandidateSegmentEventIDs.remove(dropped.eventID)
            }
            candidateSegments.removeFirst(overflow)
        }
        publishSnapshot()
    }

    /// 接收表端经 `transferFile` 同步的辅助文件（`lwr1` 路线或 `mtrace` 轨迹），按类型去重并发布快照。
    private func handleReceivedAuxiliaryFile(url: URL, kind: String, sessionID: UUID?) {
        _ = sessionID
        let normalizedKind = kind.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch normalizedKind {
        case ConnectivityKeys.routeFileKind:
            guard !receivedRouteFiles.contains(where: { $0.standardizedFileURL == url.standardizedFileURL }) else {
                return
            }
            receivedRouteFiles.append(url)
            if receivedRouteFiles.count > Self.maxRetainedAuxiliaryFiles {
                receivedRouteFiles.removeFirst(receivedRouteFiles.count - Self.maxRetainedAuxiliaryFiles)
            }
            publishSnapshot()

        case ConnectivityKeys.mtraceFileKind:
            guard !receivedMTraceFiles.contains(where: { $0.standardizedFileURL == url.standardizedFileURL }) else {
                return
            }
            receivedMTraceFiles.append(url)
            if receivedMTraceFiles.count > Self.maxRetainedAuxiliaryFiles {
                receivedMTraceFiles.removeFirst(receivedMTraceFiles.count - Self.maxRetainedAuxiliaryFiles)
            }
            publishSnapshot()

        default:
            return
        }
    }

    private func handleReceivedMessageData(_ data: Data) {
        guard foregroundGate.withLock({ $0.isActive }) else { return }
        guard let packet = try? WristTelemetryPacket.decode(data) else { return }
        guard telemetryRingBuffer.ingest(packet) else { return }
        for continuation in telemetryObservers.values {
            continuation.yield(packet)
        }
        publishSnapshot()
    }

    // MARK: - Helpers

    private func commitLinkedSession(_ sessionID: UUID) async throws(TrainingFailure) {
        try await withOutboxLock {
            guard !self.storeDamaged else {
                throw TrainingFailure.damagedStore
            }
            var candidate = self.outbox
            candidate.linkSession(sessionID)
            try await self.persistOutbox(candidate)
            self.outbox = candidate
        }
        if pendingWatchProposal?.sessionID == sessionID || pendingWatchProposal != nil {
            pendingWatchProposal = nil
        }
        pendingOutgoingProposalSessionID = nil
        telemetryRingBuffer.reset(expectedSessionID: sessionID)
        try await recoverJournalEvents()
        lastErrorMessage = nil
        publishSnapshot()
    }

    private func persistOutbox(_ candidate: PhoneSyncOutbox) async throws(TrainingFailure) {
        var sanitized = candidate
        for eventID in Array(sanitized.inFlightEventIDs) {
            sanitized.clearInFlight(eventID)
        }
        try await outboxStore.save(sanitized)
    }

    private func sendMessageWithTimeout(
        _ payload: [String: Data],
        timeoutSeconds: TimeInterval
    ) async throws(TrainingFailure) -> [String: Data] {
        let transport = self.transport
        do {
            return try await withThrowingTaskGroup(of: [String: Data].self) { group in
                group.addTask {
                    try await Self.sendMessageCancellable(payload, via: transport)
                }
                group.addTask {
                    try await Task.sleep(for: .seconds(timeoutSeconds))
                    throw TrainingFailure.interrupted
                }
                guard let first = try await group.next() else {
                    group.cancelAll()
                    throw TrainingFailure.interrupted
                }
                group.cancelAll()
                return first
            }
        } catch let failure as TrainingFailure {
            throw failure
        } catch {
            throw Self.mapTransportError(error)
        }
    }

    private static func sendMessageCancellable(
        _ payload: [String: Data],
        via transport: any PhoneWatchTransport
    ) async throws -> [String: Data] {
        let gate = OneShotMessageReplyGate()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                gate.install(continuation)
                transport.sendMessage(
                    payload,
                    replyHandler: { reply in
                        gate.resume(with: .success(reply))
                    },
                    errorHandler: { error in
                        gate.resume(with: .failure(error))
                    }
                )
            }
        } onCancel: {
            gate.resume(with: .failure(TrainingFailure.interrupted))
        }
    }

    private func sendBestEffortUnlink(sessionID: UUID) async {
        guard transport.isSupported, transport.isReachable,
              let encoded = try? WatchControlCommand.unlink(sessionID: sessionID).encoded() else {
            return
        }
        _ = try? await sendMessageWithTimeout(
            [ConnectivityKeys.controlMessageKey: encoded],
            timeoutSeconds: 2.0
        )
    }

    private func makeControlReply(ok: Bool, errorCode: String?, at unixMs: Int64) -> WatchControlReply {
        WatchControlReply(
            ok: ok,
            sessionID: outbox.linkedSessionID,
            phaseRaw: watchMirror?.phaseRaw ?? "idle",
            elapsedMs: watchMirror?.elapsedMs ?? 0,
            isPaused: watchMirror?.isPaused ?? false,
            linkedSessionID: outbox.linkedSessionID,
            errorCode: errorCode,
            repliedAtUnixMs: unixMs
        )
    }

    private func sendControlReply(
        _ reply: WatchControlReply,
        via handler: (@Sendable ([String: Data]) -> Void)?
    ) {
        guard let handler, let data = try? reply.encoded() else { return }
        handler([ConnectivityKeys.controlMessageKey: data])
    }

    private func scheduleNextRetryIfNeeded(now: Date) {
        guard !closed else { return }
        guard let linkedSessionID = outbox.linkedSessionID else {
            cancelRetryTask()
            return
        }
        let earliestRetry = outbox.pending.values
            .filter { $0.envelope.sessionID == linkedSessionID && !$0.pausedUnsupported }
            .compactMap { item -> Date? in
                guard let retry = item.nextRetryAtUTC, retry > now else { return nil }
                return retry
            }
            .min()

        guard let earliestRetry else {
            cancelRetryTask()
            return
        }

        if let scheduledRetryAt, scheduledRetryAt == earliestRetry, retryTask != nil {
            return
        }

        cancelRetryTask()
        let delay = max(0.05, earliestRetry.timeIntervalSince(now))
        scheduledRetryAt = earliestRetry
        retryTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(delay))
            } catch {
                return
            }
            guard let self else { return }
            await self.handleRetryTimerFired(expectedRetryAt: earliestRetry)
        }
    }

    private func handleRetryTimerFired(expectedRetryAt: Date) async {
        if scheduledRetryAt == expectedRetryAt {
            scheduledRetryAt = nil
            retryTask = nil
        }
        // 仅当系统或注入时钟已推进到重试时刻才触发派发，避免冻结测试时钟下忙等。
        guard clock() >= expectedRetryAt else { return }
        await pumpOutbox()
    }

    private func cancelRetryTask() {
        retryTask?.cancel()
        retryTask = nil
        scheduledRetryAt = nil
    }

    private func currentSnapshot() -> PhoneLinkSnapshot {
        PhoneLinkSnapshot(
            isSupported: transport.isSupported,
            isPaired: transport.isPaired,
            isWatchAppInstalled: transport.isWatchAppInstalled,
            isReachable: transport.isReachable,
            linkedSessionID: outbox.linkedSessionID,
            pendingWatchProposal: pendingWatchProposal,
            pendingEventCount: outbox.pending.count,
            isBacklogged: outbox.isBacklogged,
            requiresUpgrade: requiresUpgrade,
            watchMirror: watchMirror,
            telemetrySummary: telemetryRingBuffer.summary,
            lastErrorMessage: lastErrorMessage,
            candidateSegments: candidateSegments,
            receivedRouteFiles: receivedRouteFiles,
            receivedMTraceFiles: receivedMTraceFiles
        )
    }

    private func publishSnapshot() {
        let snapshot = currentSnapshot()
        guard snapshot != lastPublishedSnapshot else { return }
        lastPublishedSnapshot = snapshot
        for continuation in stateObservers.values {
            continuation.yield(snapshot)
        }
    }

    private func removeStateObserver(_ id: UUID) {
        stateObservers.removeValue(forKey: id)
    }

    private func removeTelemetryObserver(_ id: UUID) {
        telemetryObservers.removeValue(forKey: id)
    }

    private func withOutboxLock<T>(
        _ body: () async throws -> T
    ) async throws(TrainingFailure) -> T {
        while outboxLockHeld {
            await withCheckedContinuation { continuation in
                outboxLockWaiters.append(continuation)
            }
        }
        outboxLockHeld = true
        defer {
            outboxLockHeld = false
            if !outboxLockWaiters.isEmpty {
                let next = outboxLockWaiters.removeFirst()
                next.resume()
            }
        }
        do {
            return try await body()
        } catch let failure as TrainingFailure {
            throw failure
        } catch {
            throw .saveFailed
        }
    }

    private func withNonThrowingOutboxLock(_ body: () async -> Void) async {
        while outboxLockHeld {
            await withCheckedContinuation { continuation in
                outboxLockWaiters.append(continuation)
            }
        }
        outboxLockHeld = true
        defer {
            outboxLockHeld = false
            if !outboxLockWaiters.isEmpty {
                let next = outboxLockWaiters.removeFirst()
                next.resume()
            }
        }
        await body()
    }

    private static func unixMilliseconds(for date: Date) -> Int64 {
        Int64((date.timeIntervalSince1970 * 1000.0).rounded())
    }

    private static func mapTransportError(_ error: any Error) -> TrainingFailure {
        if let failure = error as? TrainingFailure {
            return failure
        }
        if let wcError = error as? WCError {
            switch wcError.code {
            case .sessionNotSupported,
                 .deviceNotPaired,
                 .watchAppNotInstalled,
                 .notReachable,
                 .sessionNotActivated:
                return .unavailable
            default:
                return .interrupted
            }
        }
        return .interrupted
    }

    private static func errorMessage(for failure: TrainingFailure) -> String {
        switch failure {
        case .denied:
            return "未获得 Apple 健康权限，无法从手机唤起手表训练。"
        case .unavailable:
            return "Apple Watch 当前不可用或不可达，本机记录已保留。"
        case .invalidInput:
            return "同步请求参数无效，未写入出站队列。"
        case .staleRevision:
            return "组修订版本冲突，请刷新后重试。"
        case .interrupted:
            return "手表通信超时或被中断，请稍后重试。"
        case .saveFailed:
            return "出站队列写入失败，请检查存储空间后重试。"
        case .damagedStore:
            return "本机同步队列文件损坏或版本过高，已保留原文件。"
        }
    }

    private static func messageForReplyError(_ errorCode: String?) -> String {
        switch errorCode {
        case "unsupportedVersion":
            return "手表端协议版本较新，请升级 iPhone 端应用。"
        case "outboxBacklogged":
            return "待同步事件积压，暂无法关联新会话。"
        case "unsolicitedLink":
            return "未找到匹配的关联提议，已拒绝本次会话绑定。"
        case let code? where !code.isEmpty:
            return "手表拒绝了操作（\(code)）。"
        default:
            return "手表未能完成该请求。"
        }
    }
}
