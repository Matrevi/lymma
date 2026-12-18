import Foundation
import TrainingCore

/// 手机端观察到的 Apple Watch 配对、显式会话关联、队列积压、候选片段、接收文件与表端镜像快照。
struct PhoneLinkSnapshot: Sendable, Equatable {
    let isSupported: Bool
    let isPaired: Bool
    let isWatchAppInstalled: Bool
    let isReachable: Bool
    let linkedSessionID: UUID?
    let pendingWatchProposal: SessionHandshake?
    let pendingEventCount: Int
    let isBacklogged: Bool
    let requiresUpgrade: Bool
    let watchMirror: WatchContextSnapshot?
    let telemetrySummary: WristTelemetrySummary
    let lastErrorMessage: String?
    let candidateSegments: [MotionSegmentSummary]
    let receivedRouteFiles: [URL]
    let receivedMTraceFiles: [URL]

    init(
        isSupported: Bool,
        isPaired: Bool,
        isWatchAppInstalled: Bool,
        isReachable: Bool,
        linkedSessionID: UUID?,
        pendingWatchProposal: SessionHandshake?,
        pendingEventCount: Int,
        isBacklogged: Bool,
        requiresUpgrade: Bool,
        watchMirror: WatchContextSnapshot?,
        telemetrySummary: WristTelemetrySummary,
        lastErrorMessage: String?,
        candidateSegments: [MotionSegmentSummary] = [],
        receivedRouteFiles: [URL] = [],
        receivedMTraceFiles: [URL] = []
    ) {
        self.isSupported = isSupported
        self.isPaired = isPaired
        self.isWatchAppInstalled = isWatchAppInstalled
        self.isReachable = isReachable
        self.linkedSessionID = linkedSessionID
        self.pendingWatchProposal = pendingWatchProposal
        self.pendingEventCount = pendingEventCount
        self.isBacklogged = isBacklogged
        self.requiresUpgrade = requiresUpgrade
        self.watchMirror = watchMirror
        self.telemetrySummary = telemetrySummary
        self.lastErrorMessage = lastErrorMessage
        self.candidateSegments = candidateSegments
        self.receivedRouteFiles = receivedRouteFiles
        self.receivedMTraceFiles = receivedMTraceFiles
    }

    static let initial = PhoneLinkSnapshot(
        isSupported: false,
        isPaired: false,
        isWatchAppInstalled: false,
        isReachable: false,
        linkedSessionID: nil,
        pendingWatchProposal: nil,
        pendingEventCount: 0,
        isBacklogged: false,
        requiresUpgrade: false,
        watchMirror: nil,
        telemetrySummary: .unavailable,
        lastErrorMessage: nil,
        candidateSegments: [],
        receivedRouteFiles: [],
        receivedMTraceFiles: []
    )
}

/// 冻结的 iPhone ↔ Apple Watch 双平面通信契约。
/// PF 仅依赖此协议与 `PhoneLinkSnapshot`，PB 在 `Adapters/` 提供真实 WatchConnectivity 实现。
protocol PhoneWatchConnectivity: Sendable {
    func activate() async
    func stateStream() async -> AsyncStream<PhoneLinkSnapshot>
    func telemetryStream() async -> AsyncStream<WristTelemetryPacket>
    func setForegroundActive(_ active: Bool) async
    func launchWatchStrengthWorkout() async throws(TrainingFailure)
    func launchWatchWorkout(kind: WorkoutActivityKind) async throws(TrainingFailure)
    @discardableResult
    func proposeSessionLink(_ sessionID: UUID) async throws(TrainingFailure) -> WatchControlReply
    @discardableResult
    func confirmWatchProposal(_ handshake: SessionHandshake) async throws(TrainingFailure) -> WatchControlReply
    func unlinkSession() async
    func enqueueSetConfirmed(
        _ savedSet: SavedSet,
        sessionID: UUID,
        elapsedMs: Int64
    ) async throws(TrainingFailure)
    func enqueueSetDeleted(
        setID: UUID,
        revision: Int,
        sessionID: UUID,
        elapsedMs: Int64
    ) async throws(TrainingFailure)
    func sendWatchCommand(
        _ command: WatchControlCommand,
        timeoutSeconds: TimeInterval
    ) async throws(TrainingFailure) -> WatchControlReply
}

extension PhoneWatchConnectivity {
    func launchWatchStrengthWorkout() async throws(TrainingFailure) {
        try await launchWatchWorkout(kind: .strength)
    }

    func launchWatchWorkout(kind: WorkoutActivityKind) async throws(TrainingFailure) {
        switch kind {
        case .strength:
            try await launchWatchStrengthWorkout()
        case .walking, .running:
            throw .unavailable
        }
    }

    func sendWatchCommand(
        _ command: WatchControlCommand
    ) async throws(TrainingFailure) -> WatchControlReply {
        try await sendWatchCommand(command, timeoutSeconds: 5.0)
    }
}
