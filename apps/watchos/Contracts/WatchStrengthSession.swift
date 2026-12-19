import Foundation
import TrainingCore

/// 手表端与手机会话的显式关联状态。禁止按时间相近自动认领。
enum WatchLinkState: Sendable, Equatable {
    case unlinked
    case pendingConfirmation(SessionHandshake)
    case linked(sessionID: UUID, clockOffsetMs: Int64)
}

/// 力量与有氧训练主快照之外的扩展状态（显式会话关联、50 Hz 腕部遥测摘要、有氧指标、腕部候选预览、收尾恢复与升级提示）。
struct WatchWorkoutExtras: Sendable, Equatable {
    let linkState: WatchLinkState
    let wearSide: WearWristSide
    let telemetrySummary: WristTelemetrySummary
    let lastConfirmedExerciseID: String?
    let requiresUpgrade: Bool
    let isRecoveringReceipt: Bool
    let healthSaveMessage: String?
    let activityKind: WorkoutActivityKind
    let cardioMetrics: CardioMetrics?
    let repCandidate: WatchRepCandidateSummary?

    init(
        linkState: WatchLinkState,
        wearSide: WearWristSide,
        telemetrySummary: WristTelemetrySummary,
        lastConfirmedExerciseID: String?,
        requiresUpgrade: Bool,
        isRecoveringReceipt: Bool,
        healthSaveMessage: String?,
        activityKind: WorkoutActivityKind = .strength,
        cardioMetrics: CardioMetrics? = nil,
        repCandidate: WatchRepCandidateSummary? = nil
    ) {
        self.linkState = linkState
        self.wearSide = wearSide
        self.telemetrySummary = telemetrySummary
        self.lastConfirmedExerciseID = lastConfirmedExerciseID
        self.requiresUpgrade = requiresUpgrade
        self.isRecoveringReceipt = isRecoveringReceipt
        self.healthSaveMessage = healthSaveMessage
        self.activityKind = activityKind
        self.cardioMetrics = cardioMetrics
        self.repCandidate = repCandidate
    }

    static let empty = WatchWorkoutExtras(
        linkState: .unlinked,
        wearSide: .unknown,
        telemetrySummary: .unavailable,
        lastConfirmedExerciseID: nil,
        requiresUpgrade: false,
        isRecoveringReceipt: false,
        healthSaveMessage: nil,
        activityKind: .strength,
        cardioMetrics: nil,
        repCandidate: nil
    )
}

/// 表端真机联调只读诊断快照，展示连接、离线出站队列、50 Hz 遥测、收据与心率期零触感约束状态。
struct WatchDiagnosticsSnapshot: Sendable, Equatable {
    let wcSupported: Bool
    let wcActivated: Bool
    let wcReachable: Bool
    let linkedSessionID: UUID?
    let pendingAckCount: Int
    let pendingSegmentCount: Int
    let pendingFileCount: Int
    let droppedTelemetryPackets: Int
    let requestedTelemetryHz: Int
    let actualTelemetryHz: Double?
    let wearSide: WearWristSide
    let receiptStatus: String
    let hapticsDisabledDuringHR: Bool

    static let unavailable = WatchDiagnosticsSnapshot(
        wcSupported: false,
        wcActivated: false,
        wcReachable: false,
        linkedSessionID: nil,
        pendingAckCount: 0,
        pendingSegmentCount: 0,
        pendingFileCount: 0,
        droppedTelemetryPackets: 0,
        requestedTelemetryHz: 50,
        actualTelemetryHz: nil,
        wearSide: .unknown,
        receiptStatus: "无活跃收据",
        hapticsDisabledDuringHR: true
    )
}

/// 扩展自 `WatchTraining` 的冻结 Apple Watch 力量与有氧训练控制契约。
/// WF 界面层仅依赖此协议与 `WatchTraining`，WB 在 `Adapters/` 提供真实实现。
protocol WatchStrengthControlling: WatchTraining {
    func extrasSnapshots() async -> AsyncStream<WatchWorkoutExtras>
    func acceptLinkProposal(_ handshake: SessionHandshake) async
    func declineLinkProposal(_ handshake: SessionHandshake) async
    func skipRest() async
    func extendRest(by seconds: TimeInterval) async
    func dismissTerminalState() async
    func recoverIfNeeded() async
    func startWorkout(kind: WorkoutActivityKind, exerciseID: String?) async
    func resetCandidateForNextSet() async
    func exportMTraceFile() async -> URL?
    func diagnosticsSnapshot() async -> WatchDiagnosticsSnapshot
}

extension WatchStrengthControlling {
    func startWorkout(kind: WorkoutActivityKind, exerciseID: String?) async {
        await startStrength()
    }

    func resetCandidateForNextSet() async {}

    func exportMTraceFile() async -> URL? {
        nil
    }

    func diagnosticsSnapshot() async -> WatchDiagnosticsSnapshot {
        .unavailable
    }
}
