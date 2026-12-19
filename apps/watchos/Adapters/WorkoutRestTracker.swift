import Foundation
import MotionKit

/// 组间休息自动判定灵敏度模式。
enum RestDetectionMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case standard
    case sensitive
    case manualOnly

    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard:
            return "标准"
        case .sensitive:
            return "灵敏"
        case .manualOnly:
            return "仅手动"
        }
    }

    var shortHint: String {
        switch self {
        case .standard:
            return "安静 2.5 秒或 6 秒无动作自动切入休息"
        case .sensitive:
            return "低强度 1.8 秒或 4.5 秒无动作更快切入休息"
        case .manualOnly:
            return "只自动计次，由你点「完成本组」进入休息"
        }
    }
}

/// 一次快照输入或手动结组后产生的状态增量。
struct RestTrackerUpdate: Equatable, Sendable {
    let completedSet: CompletedSet?
    let finalizedSetReps: Int?

    static let none = RestTrackerUpdate(completedSet: nil, finalizedSetReps: nil)

    init(completedSet: CompletedSet? = nil, finalizedSetReps: Int? = nil) {
        self.completedSet = completedSet
        self.finalizedSetReps = finalizedSetReps
    }
}

/// 组间休息判定与完成水位线状态机：
/// - 维护 `closedRepCountWatermark` 防止手动结组或灵敏提前结组与 `LiveMotionAnalyzer` 延迟切组重复计组；
/// - 暂停期间冻结休息累计时长，恢复后平滑续计且不因暂停时长误触发无动作超时。
struct WorkoutRestTracker: Sendable {
    static let sensitiveActivityThreshold = 0.045
    static let sensitiveQuietDuration: TimeInterval = 1.8
    static let sensitiveNoRepTimeout: TimeInterval = 4.5
    /// 进入休息后的稳定缓冲期（秒）：覆盖完成徽章展示、高频批量传感器 1 秒延迟批次与放手余振。
    static let restEntryGraceDuration: TimeInterval = 5.0
    /// 自动退出休息需要连续确认的有效动作次数（避免抬腕看表、喝水、走动等晃动瞬间打断休息）。
    static let restExitRepThreshold = 3
    /// 连续确认新组动作的时间窗口（秒）：超时未凑齐门槛次数时将孤立误触吸收到水位线。
    static let restExitRepWindow: TimeInterval = 8.0
    /// 退出休息的有效动作最低峰速（m/s）：真实发力举起通常 >= 0.35 m/s，微弱晃动/看表多低于 0.22 m/s；
    /// 当快照未上报峰速（<= 0，例如极简合成单测）时按有效动作放行。
    static let restExitMinRepPeakVelocity = 0.22
    private static let durationEpsilon: TimeInterval = 1e-6

    var mode: RestDetectionMode

    private(set) var completedSetsCount = 0
    private(set) var closedRepCountWatermark = 0
    private(set) var lastObservedRepCount = 0
    private(set) var lastAnalyzerSetCount = 0
    private(set) var restStartDate: Date?
    private(set) var restEnteredAt: Date?
    private(set) var restPausedAccum: TimeInterval = 0
    private(set) var restPausedAt: Date?
    private(set) var isPaused = false
    private var lastRepDate: Date?
    private var lowActivitySince: Date?
    private var pendingRestExitSince: Date?
    private var pendingRestExitPausedAccum: TimeInterval = 0
    private var pendingRestExitPausedAt: Date?

    init(mode: RestDetectionMode = .standard) {
        self.mode = mode
    }

    var displayedRepsInSet: Int {
        guard restStartDate == nil else { return 0 }
        return max(0, lastObservedRepCount - closedRepCountWatermark)
    }

    var isInRest: Bool {
        restStartDate != nil
    }

    mutating func reset() {
        completedSetsCount = 0
        closedRepCountWatermark = 0
        lastObservedRepCount = 0
        lastAnalyzerSetCount = 0
        restStartDate = nil
        restEnteredAt = nil
        restPausedAccum = 0
        restPausedAt = nil
        isPaused = false
        lastRepDate = nil
        lowActivitySince = nil
        clearPendingRestExit()
    }

    /// 扣除暂停时间后的有效休息时长（秒）。
    func restElapsed(at now: Date) -> TimeInterval {
        guard let start = restStartDate else { return 0 }
        let pausedNow = restPausedAt.map { max(0, now.timeIntervalSince($0)) } ?? 0
        return max(0, now.timeIntervalSince(start) - restPausedAccum - pausedNow)
    }

    private func restEnteredElapsed(at now: Date) -> TimeInterval {
        guard let enteredAt = restEnteredAt else { return 0 }
        let pausedNow = restPausedAt.map { max(0, now.timeIntervalSince($0)) } ?? 0
        return max(0, now.timeIntervalSince(enteredAt) - restPausedAccum - pausedNow)
    }

    private func pendingRestExitElapsed(at now: Date) -> TimeInterval {
        guard let since = pendingRestExitSince else { return 0 }
        let pausedNow = pendingRestExitPausedAt.map { max(0, now.timeIntervalSince($0)) } ?? 0
        return max(0, now.timeIntervalSince(since) - pendingRestExitPausedAccum - pausedNow)
    }

    mutating func setPaused(_ paused: Bool, at now: Date) {
        if paused {
            isPaused = true
            if restStartDate != nil, restPausedAt == nil {
                restPausedAt = now
            }
            if pendingRestExitSince != nil, pendingRestExitPausedAt == nil {
                pendingRestExitPausedAt = now
            }
            lowActivitySince = nil
        } else {
            let wasPaused = isPaused
            isPaused = false
            if let pausedAt = restPausedAt {
                restPausedAccum += max(0, now.timeIntervalSince(pausedAt))
                restPausedAt = nil
            }
            if let pausedAt = pendingRestExitPausedAt {
                pendingRestExitPausedAccum += max(0, now.timeIntervalSince(pausedAt))
                pendingRestExitPausedAt = nil
            }
            if wasPaused, lastRepDate != nil, displayedRepsInSet > 0 {
                lastRepDate = now
            }
        }
    }

    mutating func ingest(snapshot: LiveSnapshot, at now: Date) -> RestTrackerUpdate {
        // 暂停期间完全冻结休息计时与组切分：既不因手臂活动清空冻结休息，也不吞掉延迟的 setCount 边沿。
        guard !isPaused else {
            return .none
        }

        let prevRepCount = lastObservedRepCount
        lastObservedRepCount = max(lastObservedRepCount, snapshot.repCount)
        let repDelta = lastObservedRepCount - prevRepCount

        if restStartDate != nil {
            if restEnteredElapsed(at: now) + Self.durationEpsilon < Self.restEntryGraceDuration {
                // 刚进入休息的缓冲期内：吸收批量采集延迟与放手余振产生的尾随计次，绝不瞬退休息。
                if lastObservedRepCount > closedRepCountWatermark {
                    closedRepCountWatermark = lastObservedRepCount
                }
                clearPendingRestExit()
            } else {
                // 缓冲期结束后：先检查之前暂挂的未凑齐动作是否已超时过期，避免跨多次抬腕累加。
                if pendingRestExitSince != nil,
                   pendingRestExitElapsed(at: now) + Self.durationEpsilon >= Self.restExitRepWindow {
                    closedRepCountWatermark = max(closedRepCountWatermark, prevRepCount)
                    clearPendingRestExit()
                }
                // 过滤微弱非发力晃动（看表、走动、放手）：若上报峰速低于阈值则直接吸收进水位线，不累计退出。
                let isWeakNoise = repDelta > 0
                    && snapshot.lastRepPeakVelocity > 0
                    && snapshot.lastRepPeakVelocity < Self.restExitMinRepPeakVelocity
                if isWeakNoise {
                    closedRepCountWatermark = min(lastObservedRepCount, closedRepCountWatermark + repDelta)
                } else {
                    let unclosedReps = max(0, lastObservedRepCount - closedRepCountWatermark)
                    if unclosedReps >= Self.restExitRepThreshold {
                        // 连续确认达到门槛：真正开始下一组，退出休息并保留这批新组计次。
                        lastRepDate = now
                        lowActivitySince = nil
                        clearRest()
                    } else if unclosedReps > 0, repDelta > 0 {
                        // 尚未凑齐门槛：暂挂观察，不打断休息。
                        if pendingRestExitSince == nil {
                            pendingRestExitSince = now
                            pendingRestExitPausedAccum = 0
                            pendingRestExitPausedAt = nil
                        }
                    }
                }
            }
        } else if repDelta > 0 {
            lastRepDate = now
            lowActivitySince = nil
        }

        let analyzerSetEnded = snapshot.setCount > lastAnalyzerSetCount
        lastAnalyzerSetCount = max(lastAnalyzerSetCount, snapshot.setCount)

        switch mode {
        case .manualOnly:
            lowActivitySince = nil
            return .none

        case .standard:
            lowActivitySince = nil
            guard analyzerSetEnded, displayedRepsInSet > 0 else { return .none }
            return finalizeSet(restStart: backdatedRestStart(from: snapshot.restSeconds, now: now), enteredAt: now)

        case .sensitive:
            if analyzerSetEnded, displayedRepsInSet > 0 {
                return finalizeSet(restStart: backdatedRestStart(from: snapshot.restSeconds, now: now), enteredAt: now)
            }
            guard displayedRepsInSet > 0 else {
                lowActivitySince = nil
                return .none
            }
            if snapshot.activity < Self.sensitiveActivityThreshold {
                lowActivitySince = lowActivitySince ?? now
            } else {
                lowActivitySince = nil
            }
            if let lowSince = lowActivitySince,
               now.timeIntervalSince(lowSince) + Self.durationEpsilon >= Self.sensitiveQuietDuration {
                return finalizeSet(restStart: min(lowSince, now), enteredAt: now)
            }
            if let lastRep = lastRepDate,
               now.timeIntervalSince(lastRep) + Self.durationEpsilon >= Self.sensitiveNoRepTimeout {
                return finalizeSet(restStart: min(lastRep, now), enteredAt: now)
            }
            return .none
        }
    }

    mutating func completeCurrentSetManually(at now: Date) -> RestTrackerUpdate {
        guard displayedRepsInSet > 0 else { return .none }
        return finalizeSet(restStart: now, enteredAt: now)
    }

    mutating func endRestManually() {
        // 手动跳过休息时同步吸收尚未确认的单次杂波，下一组从 0 次干净起步。
        if restStartDate != nil {
            closedRepCountWatermark = max(closedRepCountWatermark, lastObservedRepCount)
        }
        clearRest()
    }

    /// 结束前吸收分析器最新累计次数，防止最后一次主线程刷新尚未送达时漏计。
    mutating func observeFinalRepCount(_ repCount: Int) {
        lastObservedRepCount = max(lastObservedRepCount, repCount)
    }

    /// 训练收尾：清空休息态，若当前组还有未结组的次数则返回该组次数并记入完成组数。
    mutating func finish() -> Int? {
        if restStartDate != nil {
            closedRepCountWatermark = max(closedRepCountWatermark, lastObservedRepCount)
        }
        clearRest()
        lowActivitySince = nil
        guard displayedRepsInSet > 0 else { return nil }
        let reps = displayedRepsInSet
        closedRepCountWatermark = lastObservedRepCount
        completedSetsCount += 1
        return reps
    }

    private func backdatedRestStart(from restSeconds: Double, now: Date) -> Date {
        let offset = restSeconds.isFinite ? max(0, restSeconds) : 0
        let backdated = now.addingTimeInterval(-offset)
        return min(backdated, now)
    }

    private mutating func finalizeSet(restStart: Date, enteredAt: Date) -> RestTrackerUpdate {
        let reps = displayedRepsInSet
        guard reps > 0 else { return .none }
        closedRepCountWatermark = lastObservedRepCount
        completedSetsCount += 1
        restStartDate = restStart
        restEnteredAt = enteredAt
        restPausedAccum = 0
        restPausedAt = isPaused ? enteredAt : nil
        lowActivitySince = nil
        clearPendingRestExit()
        return RestTrackerUpdate(
            completedSet: CompletedSet(number: completedSetsCount, reps: reps),
            finalizedSetReps: reps
        )
    }

    private mutating func clearRest() {
        restStartDate = nil
        restEnteredAt = nil
        restPausedAccum = 0
        restPausedAt = nil
        clearPendingRestExit()
    }

    private mutating func clearPendingRestExit() {
        pendingRestExitSince = nil
        pendingRestExitPausedAccum = 0
        pendingRestExitPausedAt = nil
    }
}
