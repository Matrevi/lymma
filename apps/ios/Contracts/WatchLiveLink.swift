import Foundation
import TrainingCore

/// Apple Watch 连接与可达状态快照（供 iPhone UI 展示与按钮门控）。
struct WatchConnectionState: Sendable, Equatable {
    let isSupported: Bool
    let isActivated: Bool
    let isPaired: Bool
    let isWatchAppInstalled: Bool
    let isReachable: Bool

    static let disconnected = WatchConnectionState(
        isSupported: false,
        isActivated: false,
        isPaired: false,
        isWatchAppInstalled: false,
        isReachable: false
    )
}

/// 从 iPhone 远程唤起手表训练的运动类型（映射至 `HKWorkoutConfiguration`）。
enum WatchWorkoutLaunchKind: String, Codable, Sendable, CaseIterable {
    case strength
    case running
    case free

    var displayTitle: String {
        switch self {
        case .strength: return "力量训练"
        case .running: return "跑步"
        case .free: return "自由运动"
        }
    }
}

/// 正在进行（或刚结束等待覆盖）的手表实时训练快照。
struct WatchLiveSessionSnapshot: Sendable, Equatable, Identifiable {
    let id: UUID
    let kind: WatchSessionKind
    let title: String
    let startDate: Date
    let sampleRate: Double
    let crownTowardHand: Bool
    let ended: Bool
    let endMeta: WatchSessionMeta?
    let stats: WatchLiveLink.Stats
    let routePoints: [WatchRoutePoint]
    let routeSummary: WatchRouteSummary
    let currentPaceSecondsPerKm: Double
    let sampleCount: Int
    let receivedChunks: Int
    let missingChunks: Int
    let lastDataAt: Date?
    let recentElevationDegrees: [Double]
    let recentGyroDegPerSec: [Double]
    let latestReport: WatchSessionReport?
    let latestDebugPacket: WatchLivePacket?
}

/// iPhone 本机已落盘的手表训练记录摘要（按 `id` 幂等覆盖，完整文件到达后 `isFinalFile == true`）。
struct WatchStoredSessionSummary: Codable, Sendable, Equatable, Identifiable {
    let id: UUID
    let meta: WatchSessionMeta
    let totalSets: Int
    let totalReps: Int
    let totalHandTravelMeters: Double
    let peakExplosiveness: Double
    let routeSummary: WatchRouteSummary?
    let isFinalFile: Bool
    let storedAt: Date
}

extension WatchStoredSessionSummary {
    /// 超过常规每组目标时需要复核自动分组。缺少分组也能筛出大数，不据此补组。
    static func hasUncertainGrouping(reps: Int, sets: Int?) -> Bool {
        reps > 0 && (reps - 1) / CalendarDayPlan.maxRepsPerSet >= max(1, sets ?? 0)
    }

    /// 跑步 / 步行距离：元数据距离优先（新版手表已按来源优先级取值），缺失时用轨迹距离。
    var preferredDistance: Double {
        if meta.distanceMeters.isFinite, meta.distanceMeters > 0 { return meta.distanceMeters }
        let route = routeSummary?.distance ?? 0
        return route.isFinite && route > 0 ? route : 0
    }
}

/// iPhone 端消费 Watch LiveLink v1 的统一后端契约（PB → PF，零破坏独立于 `PhoneTraining.swift`）。
protocol PhoneWatchBridge: Sendable {
    func activate() async
    func connectionStates() async -> AsyncStream<WatchConnectionState>
    func liveSessionSnapshots() async -> AsyncStream<WatchLiveSessionSnapshot?>
    func storedSessions() async -> AsyncStream<[WatchStoredSessionSummary]>
    func launchWatchWorkout(_ kind: WatchWorkoutLaunchKind) async throws(TrainingFailure)
    func sendCommand(_ command: WatchLiveLink.Command, session: UUID?) async -> WatchLiveLink.WatchStatus?
    func setRunTarget(meters: Double) async throws(TrainingFailure)
    func loadReport(sessionID: UUID) async throws(TrainingFailure) -> WatchSessionReport?
    func loadRoute(sessionID: UUID) async throws(TrainingFailure) -> [WatchRoutePoint]
    func loadSamples(sessionID: UUID) async throws(TrainingFailure) -> [WatchMotionSample]
    func deleteSession(sessionID: UUID) async throws(TrainingFailure)
    func dismissEndedLiveSession() async
}
