import Foundation
import TrainingCore

/// 手机端观察到的 Apple Watch 配对、显式会话关联、队列积压与表端镜像快照。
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
        lastErrorMessage: nil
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
    func sendWatchCommand(
        _ command: WatchControlCommand
    ) async throws(TrainingFailure) -> WatchControlReply {
        try await sendWatchCommand(command, timeoutSeconds: 5.0)
    }
}
