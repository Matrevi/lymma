import Foundation
import TrainingCore

/// iPhone 端离线语音纠偏播报器契约（PB → PF）。
protocol PhoneCoachingSpeaker: Sendable {
    func setMuted(_ muted: Bool) async
    func setUserReportedDiscomfort(_ discomfort: Bool) async
    func notifyPhaseChanged() async
    func stop() async
    @discardableResult
    func present(_ cue: CoachingCue) async -> Bool
}

/// 扩展相机计次契约（会话绑定、实时纠偏流、2D 关节点骨架流与逐次复盘摘要）。
protocol PhoneEnhancedCounter: PhoneCounter {
    func bindSession(_ sessionID: UUID?) async
    func setUserReportedDiscomfort(_ discomfort: Bool) async
    func coachingCues() async -> AsyncStream<CoachingCue>
    func poseOverlays() async -> AsyncStream<PoseOverlaySnapshot2D>
    func latestRepSummaries() async -> [RepEvaluationSummary]
}
