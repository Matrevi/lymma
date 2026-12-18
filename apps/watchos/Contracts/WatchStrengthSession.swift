import Foundation
import TrainingCore

/// 手表端与手机会话的显式关联状态。禁止按时间相近自动认领。
enum WatchLinkState: Sendable, Equatable {
    case unlinked
    case pendingConfirmation(SessionHandshake)
    case linked(sessionID: UUID, clockOffsetMs: Int64)
}

/// 力量训练主快照之外的扩展状态（显式会话关联、50 Hz 腕部遥测摘要、收尾恢复与升级提示）。
struct WatchWorkoutExtras: Sendable, Equatable {
    let linkState: WatchLinkState
    let wearSide: WearWristSide
    let telemetrySummary: WristTelemetrySummary
    let lastConfirmedExerciseID: String?
    let requiresUpgrade: Bool
    let isRecoveringReceipt: Bool
    let healthSaveMessage: String?

    static let empty = WatchWorkoutExtras(
        linkState: .unlinked,
        wearSide: .unknown,
        telemetrySummary: .unavailable,
        lastConfirmedExerciseID: nil,
        requiresUpgrade: false,
        isRecoveringReceipt: false,
        healthSaveMessage: nil
    )
}

/// 扩展自 `WatchTraining` 的冻结 Apple Watch 力量训练控制契约。
/// WF 界面层仅依赖此协议与 `WatchTraining`，WB 在 `Adapters/` 提供真实实现。
protocol WatchStrengthControlling: WatchTraining {
    func extrasSnapshots() async -> AsyncStream<WatchWorkoutExtras>
    func acceptLinkProposal(_ handshake: SessionHandshake) async
    func declineLinkProposal(_ handshake: SessionHandshake) async
    func skipRest() async
    func extendRest(by seconds: TimeInterval) async
    func dismissTerminalState() async
    func recoverIfNeeded() async
}
