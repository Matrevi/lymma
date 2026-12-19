import Foundation

/// 正式组间休息截止时间的纯规则计算。
/// 起点固定为动作结束时刻 `finishedAt`，不随确认延迟顺延；改数、补录、过期、已开新组或训练结束均不触发。
public enum RestTimerPolicy {
    public static func restUntil(
        finishedAt: Date,
        confirmedAt: Date,
        targetSeconds: TimeInterval,
        hasNextSetStarted: Bool = false,
        sessionEnded: Bool = false,
        isRevisionEdit: Bool = false,
        isBackfill: Bool = false,
        clockStable: Bool = true
    ) -> Date? {
        guard clockStable,
              !hasNextSetStarted,
              !sessionEnded,
              !isRevisionEdit,
              !isBackfill,
              targetSeconds.isFinite,
              targetSeconds > 0 else {
            return nil
        }
        let elapsed = confirmedAt.timeIntervalSince(finishedAt)
        guard elapsed.isFinite, elapsed >= 0 else {
            return nil
        }
        let remaining = targetSeconds - elapsed
        guard remaining > 0 else {
            return nil
        }
        return finishedAt.addingTimeInterval(targetSeconds)
    }
}
