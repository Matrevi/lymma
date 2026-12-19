import Foundation
import TrainingCore
import WatchConnectivity

/// `WatchConnectivityAdapter` 向力量训练适配层回调的业务桥接协议。
protocol WatchConnectivityEventHandling: AnyObject, Sendable {
    /// 处理 Plane 1 `lymmaEvent` 原始字节。
    /// 实现方必须先将账本原子落盘到 `receipt.json`，仅持久化成功后才返回应发送的 `ack`。
    func handleIncomingEventData(_ rawData: Data) async -> SyncEnvelope?

    /// 处理来自 iPhone 的 Plane 2 即时控制或显式握手指令并返回即时应答。
    func handleControlCommand(_ command: WatchControlCommand) async -> WatchControlReply

    /// 通知可达状态变化。
    func handleReachabilityChanged(_ isReachable: Bool) async
}

/// 从 `WCSessionDelegate` 同步提取的纯 `Sendable` 传输事件，避免跨隔离域传递 `[String: Any]`。
enum WatchTransportEvent: Sendable {
    case activationChanged(isActivated: Bool, isReachable: Bool)
    case reachabilityChanged(isReachable: Bool)
    case didReceiveUserInfoEventData(Data)
    case didFinishUserInfoTransfer(eventID: UUID?, errorDescription: String?)
    case didFinishSegmentTransfer(eventID: UUID?, errorDescription: String?)
    case didFinishFileTransfer(fileURL: URL, errorDescription: String?)
    case didReceiveControlMessage(Data, reply: @Sendable (Data) -> Void)
    case didReceiveControlMessageNoReply(Data)
}

/// 可注入的 WatchConnectivity 传输层抽象，便于无真机单测覆盖丢包、重复、乱序、合并与背压。
protocol WatchSessionTransport: Sendable {
    var isSupported: Bool { get }
    var isActivated: Bool { get }
    var isReachable: Bool { get }

    func setEventHandler(_ handler: @escaping @Sendable (WatchTransportEvent) -> Void)
    func activate()
    func outstandingEventIDs() -> Set<UUID>
    func outstandingSegmentEventIDs() -> Set<UUID>
    func outstandingFileTransferURLs() -> Set<URL>
    func transferEventData(_ data: Data)
    func transferSegmentData(_ data: Data)
    func transferFile(_ fileURL: URL, metadata: [String: String])
    func updateContextMirrorData(_ data: Data) throws
    func sendControlData(
        _ data: Data,
        completion: @escaping @Sendable (Result<Data, any Error>) -> Void
    )
    func sendTelemetryData(
        _ data: Data,
        completion: @escaping @Sendable (Bool) -> Void
    )
}

extension WatchSessionTransport {
    func outstandingSegmentEventIDs() -> Set<UUID> { [] }
    func outstandingFileTransferURLs() -> Set<URL> { [] }
    func transferSegmentData(_ data: Data) {}
    func transferFile(_ fileURL: URL, metadata: [String: String]) {}
}

/// 保证 WatchConnectivity 回复闭包在 Swift 6 严格并发下安全跨隔离域且最多调用一次。
private final class OnceControlReplyBox: @unchecked Sendable {
    private let lock = NSLock()
    private var handler: (([String: Any]) -> Void)?

    init(_ handler: @escaping ([String: Any]) -> Void) {
        self.handler = handler
    }

    func send(_ replyData: Data) {
        lock.lock()
        let callback = handler
        handler = nil
        lock.unlock()
        callback?([ConnectivityKeys.controlMessageKey: replyData])
    }
}

private final class OnceBoolCompletionBox: @unchecked Sendable {
    private let lock = NSLock()
    private var completion: (@Sendable (Bool) -> Void)?

    init(_ completion: @escaping @Sendable (Bool) -> Void) {
        self.completion = completion
    }

    func complete(_ value: Bool) {
        lock.lock()
        let callback = completion
        completion = nil
        lock.unlock()
        callback?(value)
    }
}

private final class OnceResultCompletionBox: @unchecked Sendable {
    private let lock = NSLock()
    private var completion: (@Sendable (Result<Data, any Error>) -> Void)?

    init(_ completion: @escaping @Sendable (Result<Data, any Error>) -> Void) {
        self.completion = completion
    }

    func complete(_ result: Result<Data, any Error>) {
        lock.lock()
        let callback = completion
        completion = nil
        lock.unlock()
        callback?(result)
    }
}

/// 防止 `sendMessage` / `sendMessageData` 超时取消时 `CheckedContinuation` 挂起、泄漏或双次恢复。
private final class OneShotContinuationGate<T: Sendable>: @unchecked Sendable {
    private enum State {
        case empty
        case waiting(CheckedContinuation<T, Never>)
        case pending(T)
        case finished
    }

    private enum InstallOutcome {
        case installed
        case resume(T)
    }

    private let lock = NSLock()
    private var state: State = .empty

    @discardableResult
    func install(_ continuation: CheckedContinuation<T, Never>, fallback: @autoclosure () -> T) -> Bool {
        let outcome: InstallOutcome = lock.withLock {
            switch state {
            case .empty:
                state = .waiting(continuation)
                return .installed
            case .pending(let value):
                state = .finished
                return .resume(value)
            case .waiting, .finished:
                return .resume(fallback())
            }
        }
        if case .resume(let value) = outcome {
            continuation.resume(returning: value)
            return false
        }
        return true
    }

    func resume(returning value: T) {
        let continuation: CheckedContinuation<T, Never>? = lock.withLock {
            switch state {
            case .empty:
                state = .pending(value)
                return nil
            case .waiting(let cont):
                state = .finished
                return cont
            case .pending, .finished:
                return nil
            }
        }
        continuation?.resume(returning: value)
    }
}

/// 真实 `WCSession` 传输封装。
final class SystemWatchSessionTransport: NSObject, WCSessionDelegate, WatchSessionTransport, @unchecked Sendable {
    private struct EventIDHeader: Decodable {
        let eventID: UUID
    }

    private let lock = NSLock()
    private var eventHandler: (@Sendable (WatchTransportEvent) -> Void)?

    var isSupported: Bool {
        WCSession.isSupported()
    }

    var isActivated: Bool {
        WCSession.isSupported() && WCSession.default.activationState == .activated
    }

    var isReachable: Bool {
        WCSession.isSupported()
            && WCSession.default.activationState == .activated
            && WCSession.default.isReachable
    }

    func setEventHandler(_ handler: @escaping @Sendable (WatchTransportEvent) -> Void) {
        lock.lock()
        eventHandler = handler
        lock.unlock()
    }

    func activate() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    func outstandingEventIDs() -> Set<UUID> {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else {
            return []
        }
        var ids = Set<UUID>()
        for transfer in WCSession.default.outstandingUserInfoTransfers {
            if let data = transfer.userInfo[ConnectivityKeys.eventUserInfoKey] as? Data,
               let eventID = Self.extractEventID(from: data) {
                ids.insert(eventID)
            }
        }
        return ids
    }

    func outstandingSegmentEventIDs() -> Set<UUID> {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else {
            return []
        }
        var ids = Set<UUID>()
        for transfer in WCSession.default.outstandingUserInfoTransfers {
            if let data = transfer.userInfo[ConnectivityKeys.segmentUserInfoKey] as? Data,
               let eventID = Self.extractEventID(from: data) {
                ids.insert(eventID)
            }
        }
        return ids
    }

    func outstandingFileTransferURLs() -> Set<URL> {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else {
            return []
        }
        return Set(WCSession.default.outstandingFileTransfers.map { $0.file.fileURL.standardizedFileURL })
    }

    func transferEventData(_ data: Data) {
        guard WCSession.isSupported() else { return }
        WCSession.default.transferUserInfo([ConnectivityKeys.eventUserInfoKey: data])
    }

    func transferSegmentData(_ data: Data) {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return }
        WCSession.default.transferUserInfo([ConnectivityKeys.segmentUserInfoKey: data])
    }

    func transferFile(_ fileURL: URL, metadata: [String: String]) {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return }
        WCSession.default.transferFile(fileURL, metadata: metadata)
    }

    func updateContextMirrorData(_ data: Data) throws {
        guard WCSession.isSupported() else {
            throw TrainingFailure.unavailable
        }
        try WCSession.default.updateApplicationContext([ConnectivityKeys.contextMirrorKey: data])
    }

    func sendControlData(
        _ data: Data,
        completion: @escaping @Sendable (Result<Data, any Error>) -> Void
    ) {
        guard WCSession.isSupported(),
              WCSession.default.activationState == .activated,
              WCSession.default.isReachable else {
            completion(.failure(TrainingFailure.unavailable))
            return
        }
        let box = OnceResultCompletionBox(completion)
        WCSession.default.sendMessage(
            [ConnectivityKeys.controlMessageKey: data],
            replyHandler: { reply in
                if let replyData = reply[ConnectivityKeys.controlMessageKey] as? Data {
                    box.complete(.success(replyData))
                } else {
                    box.complete(.failure(TrainingFailure.invalidInput))
                }
            },
            errorHandler: { error in
                box.complete(.failure(error))
            }
        )
    }

    func sendTelemetryData(
        _ data: Data,
        completion: @escaping @Sendable (Bool) -> Void
    ) {
        guard WCSession.isSupported(),
              WCSession.default.activationState == .activated,
              WCSession.default.isReachable else {
            completion(false)
            return
        }
        let box = OnceBoolCompletionBox(completion)
        WCSession.default.sendMessageData(
            data,
            replyHandler: { _ in
                box.complete(true)
            },
            errorHandler: { _ in
                box.complete(false)
            }
        )
    }

    // MARK: - WCSessionDelegate

    func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: (any Error)?
    ) {
        let activated = (activationState == .activated)
        let reachable = activated && session.isReachable
        emit(.activationChanged(isActivated: activated, isReachable: reachable))
    }

    func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.activationState == .activated && session.isReachable
        emit(.reachabilityChanged(isReachable: reachable))
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        guard let data = userInfo[ConnectivityKeys.eventUserInfoKey] as? Data else { return }
        emit(.didReceiveUserInfoEventData(data))
    }

    func session(
        _ session: WCSession,
        didReceiveMessage message: [String: Any],
        replyHandler: @escaping ([String: Any]) -> Void
    ) {
        guard let data = message[ConnectivityKeys.controlMessageKey] as? Data else {
            let reply = WatchControlReply(
                ok: false,
                sessionID: nil,
                phaseRaw: WorkoutPhase.idle.phaseRaw,
                elapsedMs: 0,
                isPaused: false,
                linkedSessionID: nil,
                errorCode: "invalidCommand",
                repliedAtUnixMs: Int64(Date().timeIntervalSince1970 * 1000)
            )
            if let encoded = try? reply.encoded() {
                replyHandler([ConnectivityKeys.controlMessageKey: encoded])
            } else {
                replyHandler([:])
            }
            return
        }
        let box = OnceControlReplyBox(replyHandler)
        emit(.didReceiveControlMessage(data, reply: { replyData in
            box.send(replyData)
        }))
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard let data = message[ConnectivityKeys.controlMessageKey] as? Data else { return }
        emit(.didReceiveControlMessageNoReply(data))
    }

    func session(
        _ session: WCSession,
        didFinish userInfoTransfer: WCSessionUserInfoTransfer,
        error: (any Error)?
    ) {
        if let segmentData = userInfoTransfer.userInfo[ConnectivityKeys.segmentUserInfoKey] as? Data {
            let segmentEventID = Self.extractEventID(from: segmentData)
            emit(.didFinishSegmentTransfer(eventID: segmentEventID, errorDescription: error?.localizedDescription))
            return
        }
        let eventID: UUID?
        if let data = userInfoTransfer.userInfo[ConnectivityKeys.eventUserInfoKey] as? Data {
            eventID = Self.extractEventID(from: data)
        } else {
            eventID = nil
        }
        emit(.didFinishUserInfoTransfer(eventID: eventID, errorDescription: error?.localizedDescription))
    }

    func session(
        _ session: WCSession,
        didFinish fileTransfer: WCSessionFileTransfer,
        error: (any Error)?
    ) {
        emit(.didFinishFileTransfer(
            fileURL: fileTransfer.file.fileURL.standardizedFileURL,
            errorDescription: error?.localizedDescription
        ))
    }

    // MARK: - Helpers

    private func emit(_ event: WatchTransportEvent) {
        lock.lock()
        let handler = eventHandler
        lock.unlock()
        handler?(event)
    }

    static func extractEventID(from data: Data) -> UUID? {
        try? JSONDecoder().decode(EventIDHeader.self, from: data).eventID
    }
}

/// Apple Watch 双平面 WatchConnectivity 适配器：
/// - Plane 1 (`transferUserInfo["lymmaEvent"]`)：可靠事件收发，persist-before-ack，待发回执按 `eventID` / `outstandingUserInfoTransfers` 合并与退避重试。
/// - Plane 2 (`updateApplicationContext["lymmaContext"]`、`sendMessage["lymmaControl"]`、`sendMessageData` 576 B `LWM1`)：即时控制、限频 UI 镜像与带背压的 50 Hz 遥测，禁止原始流落入 `transferUserInfo`。
actor WatchConnectivityAdapter {
    static let shared = WatchConnectivityAdapter()

    static let maxInFlightTelemetry = 4
    static let defaultControlTimeoutSeconds: TimeInterval = 5.0
    static let endFlushTimeoutSeconds: TimeInterval = 0.75
    static let steadyContextThrottleSeconds: TimeInterval = 1.0

    private struct PendingAck: Sendable {
        let envelope: SyncEnvelope
        let ackedEventID: UUID
        let rawData: Data
        var attemptCount: Int
        var nextRetryAt: Date?
    }

    private enum InboundQueueItem: Sendable {
        case transport(WatchTransportEvent)
        case barrier(CheckedContinuation<Void, Never>)
    }

    private let transport: any WatchSessionTransport
    private let outboxStore: WatchOutboxStore
    private let ephemeralOutboxFolder: URL?
    private let clock: @Sendable () -> Date

    private var didActivate = false
    private weak var handler: (any WatchConnectivityEventHandling)?
    private var bufferedIncomingEvents: [Data] = []

    // Plane 1: 待发回执与在途跟踪
    private var pendingAcks: [UUID: PendingAck] = [:]
    private var inFlightAckEventIDs: Set<UUID> = []
    private var ackRetryTask: Task<Void, Never>?
    private var scheduledAckRetryAt: Date?

    // 隔离持久化辅助通道（lymmaSegment 复盘草稿摘要 & transferFile 路线/mtrace 文件，绝不混入 lymmaEvent）
    private var outboxLockHeld = false
    private var outboxLockWaiters: [CheckedContinuation<Void, Never>] = []
    private var inFlightSegmentEventIDs: Set<UUID> = []
    private var inFlightFileKeys: Set<URL> = []
    private var legacyInFlightFileKeys: Set<URL> = []
    private var outboxRetryTask: Task<Void, Never>?
    private var scheduledOutboxRetryAt: Date?
    private var legacyPendingAuxiliaryFiles: [(url: URL, metadata: [String: String])] = []

    // Plane 2: 镜像节流与 50 Hz 遥测背压
    private var latestQueuedMirror: WatchContextSnapshot?
    private var lastPublishedMirror: WatchContextSnapshot?
    private var lastContextPublishAt: Date?
    private var inFlightTelemetry = 0
    private var droppedTelemetryPackets = 0

    // 严格 FIFO 入站事件泵
    private let inboundContinuation: AsyncStream<InboundQueueItem>.Continuation
    private var pendingInboundStream: AsyncStream<InboundQueueItem>?
    private var inboundPumpTask: Task<Void, Never>?

    init(
        transport: any WatchSessionTransport = SystemWatchSessionTransport(),
        outboxStore: WatchOutboxStore? = nil,
        clock: @escaping @Sendable () -> Date = Date.init
    ) {
        self.transport = transport
        if let outboxStore {
            self.outboxStore = outboxStore
            self.ephemeralOutboxFolder = nil
        } else if transport is SystemWatchSessionTransport {
            self.outboxStore = WatchOutboxStore()
            self.ephemeralOutboxFolder = nil
        } else {
            let isolatedFolder = FileManager.default.temporaryDirectory.appending(
                path: "lymma-watch-outbox-\(UUID().uuidString)",
                directoryHint: .isDirectory
            )
            self.outboxStore = WatchOutboxStore(folder: isolatedFolder)
            self.ephemeralOutboxFolder = isolatedFolder
        }
        self.clock = clock
        let (stream, continuation) = AsyncStream<InboundQueueItem>.makeStream(bufferingPolicy: .unbounded)
        self.inboundContinuation = continuation
        self.pendingInboundStream = stream
    }

    deinit {
        inboundContinuation.finish()
        inboundPumpTask?.cancel()
        ackRetryTask?.cancel()
        outboxRetryTask?.cancel()
        if let ephemeralOutboxFolder {
            try? FileManager.default.removeItem(at: ephemeralOutboxFolder)
        }
    }

    var isReachable: Bool {
        transport.isActivated && transport.isReachable
    }

    var droppedTelemetryCount: Int {
        droppedTelemetryPackets
    }

    var pendingAckCount: Int {
        pendingAcks.count
    }

    var nextScheduledAckRetryAt: Date? {
        scheduledAckRetryAt
    }

    /// 返回连接层与持久化出站队列的只读诊断统计，供 `HealthKitWorkoutAdapter.diagnosticsSnapshot()` 聚合。
    func connectivityDiagnostics() async -> (
        supported: Bool,
        activated: Bool,
        reachable: Bool,
        pendingAcks: Int,
        pendingSegments: Int,
        pendingFiles: Int,
        droppedTelemetry: Int
    ) {
        let (pendingFilesCount, pendingSegmentsCount) = await withOutboxLock {
            let filesCount = await self.outboxStore.pendingFiles().count
            let segmentsCount = await self.outboxStore.pendingSegments().count
            return (filesCount, segmentsCount)
        }
        return (
            supported: transport.isSupported,
            activated: transport.isActivated,
            reachable: transport.isActivated && transport.isReachable,
            pendingAcks: pendingAcks.count,
            pendingSegments: pendingSegmentsCount,
            pendingFiles: pendingFilesCount + legacyPendingAuxiliaryFiles.count,
            droppedTelemetry: droppedTelemetryPackets
        )
    }

    /// 幂等激活 WatchConnectivity；应在 App 启动早期调用以接收冷启动补传。
    func activate() async {
        ensureInboundPumpStarted()
        guard !didActivate else { return }
        didActivate = true
        let continuation = inboundContinuation
        transport.setEventHandler { event in
            continuation.yield(.transport(event))
        }
        transport.activate()
        if transport.isActivated {
            pumpPendingAcks()
            await flushPendingAuxiliaryTransfers()
            if let mirror = latestQueuedMirror {
                publishContextMirror(mirror, force: true)
            }
        }
    }

    /// 绑定或替换业务事件处理器，并立即按顺序排空绑定前暂存的 `lymmaEvent`。
    func bind(handler: any WatchConnectivityEventHandling) async {
        ensureInboundPumpStarted()
        self.handler = handler
        if !bufferedIncomingEvents.isEmpty {
            let queued = bufferedIncomingEvents
            bufferedIncomingEvents.removeAll()
            for rawData in queued {
                await dispatchIncomingEvent(rawData)
            }
        }
    }

    /// 供测试等待所有已进入 FIFO 队列的传输层回调全部执行完毕。
    func waitUntilIdle() async {
        ensureInboundPumpStarted()
        await withCheckedContinuation { continuation in
            inboundContinuation.yield(.barrier(continuation))
        }
    }

    private func ensureInboundPumpStarted() {
        guard inboundPumpTask == nil, let stream = pendingInboundStream else { return }
        pendingInboundStream = nil
        inboundPumpTask = Task { [weak self] in
            for await item in stream {
                guard let self else { return }
                switch item {
                case .transport(let event):
                    await self.processTransportEvent(event)
                case .barrier(let done):
                    done.resume()
                }
            }
        }
    }

    // MARK: - Auxiliary Isolated Channels (lymmaSegment & transferFile)

    /// 经完全隔离的 `transferUserInfo["lymmaSegment"]` 通道上报腕部组级候选摘要。
    /// 先持久化至 `WatchOutboxStore`，再在已激活且非在途/未排队时派发；绝不混入 `lymmaEvent` 队列，也无需对端回发 `ack`。
    func sendSegmentSummary(_ summary: MotionSegmentSummary) async {
        guard let encoded = try? summary.encoded() else { return }
        let now = clock()
        let persisted = await withOutboxLock { () -> Bool in
            do {
                try await self.outboxStore.enqueueSegment(
                    eventID: summary.eventID,
                    rawData: encoded,
                    now: now
                )
                return true
            } catch {
                return false
            }
        }
        if persisted {
            await flushPendingAuxiliaryTransfers()
        } else if transport.isActivated {
            let outstanding = transport.outstandingSegmentEventIDs()
            if !inFlightSegmentEventIDs.contains(summary.eventID) && !outstanding.contains(summary.eventID) {
                inFlightSegmentEventIDs.insert(summary.eventID)
                transport.transferSegmentData(encoded)
            }
        }
    }

    /// 原子暂存受保护辅助文件（如 `.lwr1` 有氧路线、`.mtrace.jsonl` 运动轨迹）至 `WatchOutboxStore`，
    /// 已激活时经 `WCSession.transferFile` 派发，返回持久化文件 `URL`。
    @discardableResult
    func stageAndTransferAuxiliaryFile(
        data: Data,
        fileExtension: String,
        kind: String,
        sessionID: UUID
    ) async -> URL? {
        let now = clock()
        let staged: (PendingWatchFile, URL)? = await withOutboxLock {
            try? await self.outboxStore.stageFile(
                data: data,
                fileExtension: fileExtension,
                kind: kind,
                sessionID: sessionID,
                now: now
            )
        }
        guard let (_, fileURL) = staged else {
            return nil
        }
        await flushPendingAuxiliaryTransfers()
        return fileURL
    }

    /// 经 `WCSession.transferFile` 传输辅助二进制/轨迹文件（向后兼容旧版直接传 URL 调用方）。
    func transferAuxiliaryFile(_ fileURL: URL, kind: String, sessionID: UUID) {
        let metadata: [String: String] = [
            ConnectivityKeys.fileKindKey: kind,
            ConnectivityKeys.fileSessionIDKey: sessionID.uuidString,
        ]
        let key = WatchOutboxStore.canonicalFileURL(fileURL)
        guard transport.isActivated else {
            if !legacyPendingAuxiliaryFiles.contains(where: { WatchOutboxStore.canonicalFileURL($0.url) == key }) {
                legacyPendingAuxiliaryFiles.append((url: fileURL, metadata: metadata))
            }
            return
        }
        let outstanding = Set(transport.outstandingFileTransferURLs().map(WatchOutboxStore.canonicalFileURL))
        guard !inFlightFileKeys.contains(key),
              !legacyInFlightFileKeys.contains(key),
              !outstanding.contains(key) else {
            return
        }
        legacyInFlightFileKeys.insert(key)
        transport.transferFile(fileURL, metadata: metadata)
    }

    private func flushPendingAuxiliaryTransfers() async {
        await withOutboxLock {
            await self.flushPendingAuxiliaryTransfersLocked(now: self.clock())
        }
    }

    private func flushPendingAuxiliaryTransfersLocked(now: Date) async {
        guard transport.isActivated else {
            cancelOutboxRetryTask()
            return
        }

        // 1. 派发持久化待发 lymmSegment 摘要（与系统 outstandingUserInfoTransfers 合并并尊重退避时间）
        let segments = await outboxStore.pendingSegments()
        let validSegmentIDs = Set(segments.map(\.eventID))
        inFlightSegmentEventIDs.formIntersection(validSegmentIDs)
        let outstandingSegments = transport.outstandingSegmentEventIDs()

        for segment in segments {
            if inFlightSegmentEventIDs.contains(segment.eventID)
                || outstandingSegments.contains(segment.eventID) {
                continue
            }
            if let retryAt = segment.nextRetryAtUTC, retryAt > now {
                continue
            }
            inFlightSegmentEventIDs.insert(segment.eventID)
            transport.transferSegmentData(segment.rawData)
        }

        // 2. 派发持久化待发辅助文件（与系统 outstandingFileTransfers 合并并尊重退避时间；兼容沙盒容器路径迁移）
        let files = await outboxStore.pendingFiles()
        let validFileKeys = Set(files.map { WatchOutboxStore.canonicalFileURL($0.1) })
        inFlightFileKeys.formIntersection(validFileKeys)
        let rawOutstandingFiles = transport.outstandingFileTransferURLs()
        let outstandingFiles = Set(rawOutstandingFiles.map(WatchOutboxStore.canonicalFileURL))
        let outboxFolderName = outboxStore.folderURL.lastPathComponent
        let outstandingOutboxFileNames = Set(
            rawOutstandingFiles.compactMap { url -> String? in
                let standardized = url.standardizedFileURL
                return standardized.deletingLastPathComponent().lastPathComponent == outboxFolderName
                    ? standardized.lastPathComponent
                    : nil
            }
        )

        for (entry, fileURL) in files {
            let key = WatchOutboxStore.canonicalFileURL(fileURL)
            if inFlightFileKeys.contains(key)
                || outstandingFiles.contains(key)
                || outstandingOutboxFileNames.contains(entry.fileName) {
                continue
            }
            if let retryAt = entry.nextRetryAtUTC, retryAt > now {
                continue
            }
            inFlightFileKeys.insert(key)
            transport.transferFile(fileURL, metadata: entry.transferMetadata)
        }

        // 3. 派发向后兼容的旧版内存待发文件
        if !legacyPendingAuxiliaryFiles.isEmpty {
            let queuedFiles = legacyPendingAuxiliaryFiles
            legacyPendingAuxiliaryFiles.removeAll()
            for item in queuedFiles {
                let key = WatchOutboxStore.canonicalFileURL(item.url)
                if inFlightFileKeys.contains(key)
                    || legacyInFlightFileKeys.contains(key)
                    || outstandingFiles.contains(key) {
                    continue
                }
                legacyInFlightFileKeys.insert(key)
                transport.transferFile(item.url, metadata: item.metadata)
            }
        }

        scheduleNextOutboxRetryIfNeeded(
            files: files,
            segments: segments,
            outstandingFiles: outstandingFiles,
            outstandingOutboxFileNames: outstandingOutboxFileNames,
            outstandingSegments: outstandingSegments,
            now: now
        )
    }

    private func handleFinishedFileTransfer(fileURL: URL, errorDescription: String?) async {
        let key = WatchOutboxStore.canonicalFileURL(fileURL)
        await withOutboxLock {
            let now = self.clock()
            self.inFlightFileKeys.remove(key)
            self.legacyInFlightFileKeys.remove(key)
            // 同时移除可能因沙盒容器路径变更而以旧 canonical key 登记的在途记录
            let targetFileName = fileURL.standardizedFileURL.lastPathComponent
            self.inFlightFileKeys = self.inFlightFileKeys.filter { $0.lastPathComponent != targetFileName }
            if errorDescription == nil {
                await self.outboxStore.removeFile(matchingURL: fileURL)
            } else {
                await self.outboxStore.markFileTransferFailed(matchingURL: fileURL, now: now)
            }
            // 立即复检并派发任何此时已到期的其他待发项，防止无关传输完成误取消即将到期的重试定时。
            await self.flushPendingAuxiliaryTransfersLocked(now: now)
        }
    }

    private func handleFinishedSegmentTransfer(eventID: UUID?, errorDescription: String?) async {
        guard let eventID else { return }
        await withOutboxLock {
            let now = self.clock()
            self.inFlightSegmentEventIDs.remove(eventID)
            if errorDescription == nil {
                await self.outboxStore.removeSegment(eventID: eventID)
            } else {
                await self.outboxStore.markSegmentFailed(eventID: eventID, now: now)
            }
            await self.flushPendingAuxiliaryTransfersLocked(now: now)
        }
    }

    private func scheduleNextOutboxRetryIfNeeded(
        files: [(PendingWatchFile, URL)],
        segments: [PendingWatchSegment],
        outstandingFiles: Set<URL>,
        outstandingOutboxFileNames: Set<String>,
        outstandingSegments: Set<UUID>,
        now: Date
    ) {
        guard transport.isActivated else {
            cancelOutboxRetryTask()
            return
        }

        var earliestFutureRetry: Date?
        var hasOverduePending = false

        for (entry, fileURL) in files {
            let key = WatchOutboxStore.canonicalFileURL(fileURL)
            if inFlightFileKeys.contains(key)
                || outstandingFiles.contains(key)
                || outstandingOutboxFileNames.contains(entry.fileName) {
                continue
            }
            guard let retryAt = entry.nextRetryAtUTC else { continue }
            if retryAt > now {
                earliestFutureRetry = earliestFutureRetry.map { min($0, retryAt) } ?? retryAt
            } else {
                hasOverduePending = true
            }
        }

        for segment in segments {
            if inFlightSegmentEventIDs.contains(segment.eventID)
                || outstandingSegments.contains(segment.eventID) {
                continue
            }
            guard let retryAt = segment.nextRetryAtUTC else { continue }
            if retryAt > now {
                earliestFutureRetry = earliestFutureRetry.map { min($0, retryAt) } ?? retryAt
            } else {
                hasOverduePending = true
            }
        }

        let targetRetryAt: Date?
        if hasOverduePending {
            targetRetryAt = now.addingTimeInterval(0.05)
        } else {
            targetRetryAt = earliestFutureRetry
        }

        guard let earliestRetry = targetRetryAt else {
            cancelOutboxRetryTask()
            return
        }

        if let scheduledOutboxRetryAt, scheduledOutboxRetryAt == earliestRetry, outboxRetryTask != nil {
            return
        }

        cancelOutboxRetryTask()
        let delay = min(WatchOutboxStore.maxBackoffSeconds, max(0.05, earliestRetry.timeIntervalSince(now)))
        scheduledOutboxRetryAt = earliestRetry
        outboxRetryTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(delay))
            } catch {
                return
            }
            await self?.handleOutboxRetryTimerFired(expectedRetryAt: earliestRetry)
        }
    }

    private func handleOutboxRetryTimerFired(expectedRetryAt: Date) async {
        if scheduledOutboxRetryAt == expectedRetryAt {
            scheduledOutboxRetryAt = nil
            outboxRetryTask = nil
        }
        guard !Task.isCancelled, transport.isActivated else { return }
        let now = clock()
        if now < expectedRetryAt {
            // 防止 ContinuousClock 与 wall-clock 轻微漂移/回拨导致退避任务永久丢失。
            let remaining = min(WatchOutboxStore.maxBackoffSeconds, max(0.05, expectedRetryAt.timeIntervalSince(now)))
            scheduledOutboxRetryAt = expectedRetryAt
            outboxRetryTask = Task { [weak self] in
                do {
                    try await Task.sleep(for: .seconds(remaining))
                } catch {
                    return
                }
                await self?.handleOutboxRetryTimerFired(expectedRetryAt: expectedRetryAt)
            }
            return
        }
        await flushPendingAuxiliaryTransfers()
    }

    private func cancelOutboxRetryTask() {
        outboxRetryTask?.cancel()
        outboxRetryTask = nil
        scheduledOutboxRetryAt = nil
    }

    private func withOutboxLock<T>(_ body: () async -> T) async -> T {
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
        return await body()
    }

    // MARK: - Plane 2: Context Mirror

    /// 发布表端可覆盖 UI 镜像。
    /// 阶段/暂停/关联/休息/确认次数变化时立即发布；稳态计时每秒最多 1 次。
    func publishContextMirror(_ snapshot: WatchContextSnapshot, force: Bool = false) {
        latestQueuedMirror = snapshot
        guard transport.isActivated else { return }

        let now = clock()
        if !force, let previous = lastPublishedMirror, !hasStructuralChange(from: previous, to: snapshot) {
            if let lastAt = lastContextPublishAt,
               now.timeIntervalSince(lastAt) < Self.steadyContextThrottleSeconds {
                return
            }
        }

        guard let encoded = try? snapshot.encoded() else { return }
        do {
            try transport.updateContextMirrorData(encoded)
            lastPublishedMirror = snapshot
            lastContextPublishAt = now
        } catch {
            // UI 镜像允许丢失，下次更新或激活时覆盖重发。
        }
    }

    // MARK: - Plane 2: Instant Control Messages

    func sendControlMessage(
        _ command: WatchControlCommand,
        timeoutSeconds: TimeInterval = WatchConnectivityAdapter.defaultControlTimeoutSeconds
    ) async -> WatchControlReply? {
        guard transport.isActivated && transport.isReachable else {
            return nil
        }
        guard let encoded = try? command.encoded() else {
            return nil
        }
        let transportRef = transport
        let boundedTimeout = max(0.05, timeoutSeconds)

        return await withTaskGroup(of: WatchControlReply?.self) { group in
            group.addTask {
                await Self.sendControlCancellable(encoded, via: transportRef)
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(boundedTimeout))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    private static func sendControlCancellable(
        _ encoded: Data,
        via transport: any WatchSessionTransport
    ) async -> WatchControlReply? {
        let gate = OneShotContinuationGate<WatchControlReply?>()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard gate.install(continuation, fallback: nil) else { return }
                transport.sendControlData(encoded) { result in
                    switch result {
                    case .success(let replyData):
                        gate.resume(returning: try? WatchControlReply.decode(replyData))
                    case .failure:
                        gate.resume(returning: nil)
                    }
                }
            }
        } onCancel: {
            gate.resume(returning: nil)
        }
    }

    // MARK: - Plane 2: 50 Hz Wrist Telemetry & End Flush

    /// 仅在已激活、可达且在途包 < 4 时经 `sendMessageData` 发送 576 B `LWM1` 包；
    /// 否则立即丢弃并计数，严禁落入 `transferUserInfo`。
    @discardableResult
    func sendTelemetryPacket(_ packet: WristTelemetryPacket) -> Bool {
        guard transport.isActivated,
              transport.isReachable,
              inFlightTelemetry < Self.maxInFlightTelemetry else {
            droppedTelemetryPackets += 1
            return false
        }
        guard let wireData = try? packet.encoded(),
              wireData.count == WristTelemetryPacket.wireByteCount else {
            droppedTelemetryPackets += 1
            return false
        }

        inFlightTelemetry += 1
        transport.sendTelemetryData(wireData) { [weak self] succeeded in
            Task { [weak self] in
                await self?.finishTelemetrySend(succeeded: succeeded)
            }
        }
        return true
    }

    /// 结束前同步刷出最后一包 50 Hz 遥测，再更新结束态 `applicationContext` 镜像，消除结束竞态。
    func flushTelemetryAndMirrorBeforeEnd(
        _ finalPacket: WristTelemetryPacket?,
        endMirror: WatchContextSnapshot,
        timeoutSeconds: TimeInterval = WatchConnectivityAdapter.endFlushTimeoutSeconds
    ) async {
        if let finalPacket {
            if transport.isActivated,
               transport.isReachable,
               let wireData = try? finalPacket.encoded(),
               wireData.count == WristTelemetryPacket.wireByteCount {
                let transportRef = transport
                let timeout = max(0.05, timeoutSeconds)
                let delivered = await withTaskGroup(of: Bool.self) { group in
                    group.addTask {
                        await Self.sendTelemetryCancellable(wireData, via: transportRef)
                    }
                    group.addTask {
                        try? await Task.sleep(for: .seconds(timeout))
                        return false
                    }
                    let result = await group.next() ?? false
                    group.cancelAll()
                    return result
                }
                if !delivered {
                    droppedTelemetryPackets += 1
                }
            } else {
                droppedTelemetryPackets += 1
            }
        }
        publishContextMirror(endMirror, force: true)
    }

    private static func sendTelemetryCancellable(
        _ wireData: Data,
        via transport: any WatchSessionTransport
    ) async -> Bool {
        let gate = OneShotContinuationGate<Bool>()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard gate.install(continuation, fallback: false) else { return }
                transport.sendTelemetryData(wireData) { ok in
                    gate.resume(returning: ok)
                }
            }
        } onCancel: {
            gate.resume(returning: false)
        }
    }

    // MARK: - Private Event Handling

    private func processTransportEvent(_ event: WatchTransportEvent) async {
        switch event {
        case .activationChanged(let isActivated, let isReachable):
            if isActivated {
                resetBackoffForRetry()
                pumpPendingAcks()
                await flushPendingAuxiliaryTransfers()
                if let mirror = latestQueuedMirror {
                    publishContextMirror(mirror, force: true)
                }
            } else {
                cancelAckRetryTask()
                inFlightAckEventIDs.removeAll()
                await withOutboxLock {
                    self.cancelOutboxRetryTask()
                    self.inFlightFileKeys.removeAll()
                    self.legacyInFlightFileKeys.removeAll()
                    self.inFlightSegmentEventIDs.removeAll()
                }
            }
            await handler?.handleReachabilityChanged(isActivated && isReachable)

        case .reachabilityChanged(let isReachable):
            if isReachable {
                resetBackoffForRetry()
                pumpPendingAcks()
                await flushPendingAuxiliaryTransfers()
            }
            await handler?.handleReachabilityChanged(transport.isActivated && isReachable)

        case .didReceiveUserInfoEventData(let rawData):
            await dispatchIncomingEvent(rawData)

        case .didFinishUserInfoTransfer(let eventID, let errorDescription):
            handleFinishedAckTransfer(eventID: eventID, errorDescription: errorDescription)

        case .didFinishSegmentTransfer(let eventID, let errorDescription):
            await handleFinishedSegmentTransfer(eventID: eventID, errorDescription: errorDescription)

        case .didFinishFileTransfer(let fileURL, let errorDescription):
            await handleFinishedFileTransfer(fileURL: fileURL, errorDescription: errorDescription)

        case .didReceiveControlMessage(let data, let reply):
            await handleIncomingControlMessage(data, reply: reply)

        case .didReceiveControlMessageNoReply(let data):
            await handleIncomingControlMessage(data, reply: nil)
        }
    }

    private func dispatchIncomingEvent(_ rawData: Data) async {
        guard let handler else {
            bufferedIncomingEvents.append(rawData)
            return
        }
        guard let ack = await handler.handleIncomingEventData(rawData) else {
            return
        }
        enqueueAck(ack)
        pumpPendingAcks()
    }

    private func enqueueAck(_ ack: SyncEnvelope) {
        // 严格防线：手表只允许向 lymmEvent 队列发送规范的 watch -> phone ack，绝不发送遥测、关键点或 hkWorkoutUUID。
        guard ack.source == .watch,
              case .ack(let payload) = ack.payload,
              let rawData = try? ack.encoded() else {
            return
        }

        // 若同一会话内针对同一 ackedEventID 已有未完成回执，直接合并，不重复入队。
        if pendingAcks.values.contains(where: {
            $0.envelope.sessionID == ack.sessionID && $0.ackedEventID == payload.ackedEventID
        }) {
            return
        }

        pendingAcks[ack.eventID] = PendingAck(
            envelope: ack,
            ackedEventID: payload.ackedEventID,
            rawData: rawData,
            attemptCount: 0,
            nextRetryAt: nil
        )
    }

    private func pumpPendingAcks() {
        guard transport.isActivated else { return }

        let validPendingIDs = Set(pendingAcks.keys)
        inFlightAckEventIDs.formIntersection(validPendingIDs)

        let outstanding = transport.outstandingEventIDs()
        let now = clock()

        let ordered = pendingAcks.values.sorted { lhs, rhs in
            if lhs.envelope.sequence != rhs.envelope.sequence {
                return lhs.envelope.sequence < rhs.envelope.sequence
            }
            return lhs.envelope.eventID.uuidString < rhs.envelope.eventID.uuidString
        }

        for item in ordered {
            let id = item.envelope.eventID
            if inFlightAckEventIDs.contains(id) || outstanding.contains(id) {
                continue
            }
            if let retryAt = item.nextRetryAt, retryAt > now {
                continue
            }
            var updated = item
            updated.attemptCount += 1
            updated.nextRetryAt = nil
            pendingAcks[id] = updated
            inFlightAckEventIDs.insert(id)
            transport.transferEventData(updated.rawData)
        }

        scheduleNextAckRetryIfNeeded(now: now)
    }

    private func handleFinishedAckTransfer(eventID: UUID?, errorDescription: String?) {
        guard let eventID else { return }
        inFlightAckEventIDs.remove(eventID)
        let now = clock()

        if errorDescription == nil {
            pendingAcks.removeValue(forKey: eventID)
            scheduleNextAckRetryIfNeeded(now: now)
            return
        }

        guard var item = pendingAcks[eventID] else {
            scheduleNextAckRetryIfNeeded(now: now)
            return
        }
        let effectiveAttempt = max(1, item.attemptCount)
        let exponent = min(effectiveAttempt - 1, 8)
        let delaySeconds = min(300.0, Double(1 << exponent) * 2.0)
        item.nextRetryAt = now.addingTimeInterval(delaySeconds)
        pendingAcks[eventID] = item
        scheduleNextAckRetryIfNeeded(now: now)
    }

    private func resetBackoffForRetry() {
        cancelAckRetryTask()
        for key in pendingAcks.keys {
            pendingAcks[key]?.nextRetryAt = nil
        }
    }

    private func scheduleNextAckRetryIfNeeded(now: Date) {
        guard transport.isActivated else {
            cancelAckRetryTask()
            return
        }
        let earliestRetry = pendingAcks.values
            .compactMap(\.nextRetryAt)
            .filter { $0 > now }
            .min()

        guard let earliestRetry else {
            cancelAckRetryTask()
            return
        }

        if let scheduledAckRetryAt, scheduledAckRetryAt == earliestRetry, ackRetryTask != nil {
            return
        }

        cancelAckRetryTask()
        let delay = max(0.05, earliestRetry.timeIntervalSince(now))
        scheduledAckRetryAt = earliestRetry
        ackRetryTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(delay))
            } catch {
                return
            }
            await self?.handleAckRetryTimerFired(expectedRetryAt: earliestRetry)
        }
    }

    private func handleAckRetryTimerFired(expectedRetryAt: Date) {
        if scheduledAckRetryAt == expectedRetryAt {
            scheduledAckRetryAt = nil
            ackRetryTask = nil
        }
        guard !Task.isCancelled, transport.isActivated else { return }
        let now = clock()
        if now < expectedRetryAt {
            let remaining = min(300.0, max(0.05, expectedRetryAt.timeIntervalSince(now)))
            scheduledAckRetryAt = expectedRetryAt
            ackRetryTask = Task { [weak self] in
                do {
                    try await Task.sleep(for: .seconds(remaining))
                } catch {
                    return
                }
                await self?.handleAckRetryTimerFired(expectedRetryAt: expectedRetryAt)
            }
            return
        }
        pumpPendingAcks()
    }

    private func cancelAckRetryTask() {
        ackRetryTask?.cancel()
        ackRetryTask = nil
        scheduledAckRetryAt = nil
    }

    private func handleIncomingControlMessage(
        _ data: Data,
        reply: (@Sendable (Data) -> Void)?
    ) async {
        let nowUnixMs = Int64(clock().timeIntervalSince1970 * 1000)
        guard let command = try? WatchControlCommand.decode(data) else {
            let errorReply = WatchControlReply(
                ok: false,
                sessionID: nil,
                phaseRaw: WorkoutPhase.idle.phaseRaw,
                elapsedMs: 0,
                isPaused: false,
                linkedSessionID: nil,
                errorCode: "invalidCommand",
                repliedAtUnixMs: nowUnixMs
            )
            if let reply, let encoded = try? errorReply.encoded() {
                reply(encoded)
            }
            return
        }

        guard let handler else {
            let errorReply = WatchControlReply(
                ok: false,
                sessionID: nil,
                phaseRaw: WorkoutPhase.idle.phaseRaw,
                elapsedMs: 0,
                isPaused: false,
                linkedSessionID: nil,
                errorCode: "handlerUnavailable",
                repliedAtUnixMs: nowUnixMs
            )
            if let reply, let encoded = try? errorReply.encoded() {
                reply(encoded)
            }
            return
        }

        let response = await handler.handleControlCommand(command)
        if let reply, let encoded = try? response.encoded() {
            reply(encoded)
        }
    }

    private func finishTelemetrySend(succeeded: Bool) {
        inFlightTelemetry = max(0, inFlightTelemetry - 1)
        if !succeeded {
            droppedTelemetryPackets += 1
        }
    }

    private func hasStructuralChange(
        from previous: WatchContextSnapshot,
        to current: WatchContextSnapshot
    ) -> Bool {
        previous.sessionID != current.sessionID
            || previous.phaseRaw != current.phaseRaw
            || previous.isPaused != current.isPaused
            || previous.lastConfirmedReps != current.lastConfirmedReps
            || previous.restUntilUTC != current.restUntilUTC
            || previous.wearSide != current.wearSide
            || previous.activityKind != current.activityKind
            || previous.candidateReps != current.candidateReps
            || previous.candidatePendingReview != current.candidatePendingReview
    }
}
