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

/// 扩展相机计次契约（在保持 `PhoneCounter` 零破坏兼容前提下，暴露会话绑定、工作侧、实时纠偏流与逐次复盘摘要）。
protocol PhoneEnhancedCounter: PhoneCounter {
    func bindSession(_ sessionID: UUID?) async
    func setWorkingSide(_ side: WorkingSide?) async
    func setUserReportedDiscomfort(_ discomfort: Bool) async
    func coachingCues() async -> AsyncStream<CoachingCue>
    func latestRepSummaries() async -> [RepEvaluationSummary]
}
