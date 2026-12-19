import Foundation

/// 2D 归一化关键点与置信度（由相机适配层从 Vision 输出投影而来）。
public struct PosePoint2D: Sendable, Codable, Equatable {
    public let x: Double
    public let y: Double
    public let confidence: Double

    public init(x: Double, y: Double, confidence: Double) {
        self.x = x
        self.y = y
        self.confidence = confidence
    }
}

/// 单侧下肢三个关键点（髋、膝、踝）。
public struct LegLandmarks2D: Sendable, Codable, Equatable {
    public let hip: PosePoint2D
    public let knee: PosePoint2D
    public let ankle: PosePoint2D

    public init(hip: PosePoint2D, knee: PosePoint2D, ankle: PosePoint2D) {
        self.hip = hip
        self.knee = knee
        self.ankle = ankle
    }

    public var minimumConfidence: Double {
        min(hip.confidence, min(knee.confidence, ankle.confidence))
    }

    /// 计算髋-膝-踝平面夹角（度）；关节重合时返回 nil。
    public func kneeAngleDegrees() -> Double? {
        let ux = hip.x - knee.x
        let uy = hip.y - knee.y
        let vx = ankle.x - knee.x
        let vy = ankle.y - knee.y
        let lenU = sqrt(ux * ux + uy * uy)
        let lenV = sqrt(vx * vx + vy * vy)
        guard lenU >= 1e-4, lenV >= 1e-4 else { return nil }
        let cosine = max(-1.0, min(1.0, (ux * vx + uy * vy) / (lenU * lenV)))
        return acos(cosine) * 180.0 / .pi
    }
}

/// 单帧 2D 姿态摘要（包含 2D 人数校验结果）。
public struct PoseFrame2D: Sendable, Codable, Equatable {
    public let timestampMs: Int64
    public let personCount: Int
    public let left: LegLandmarks2D?
    public let right: LegLandmarks2D?

    public init(
        timestampMs: Int64,
        personCount: Int,
        left: LegLandmarks2D?,
        right: LegLandmarks2D?
    ) {
        self.timestampMs = timestampMs
        self.personCount = personCount
        self.left = left
        self.right = right
    }
}

/// 深蹲状态机输出（纯值，供 `VisionPhoneCounter` 映射为 `CounterState`）。
public enum RepEngineUpdate: Sendable, Equatable {
    case calibrating
    case counting(Int)
    case paused(completed: Int, reason: String)
    case suggestReview(completed: Int)
}

/// 徒手深蹲 2D 回归计次状态机。
/// 参数遵循 `docs/modules/coach.md`：单人校验、置信度 >= 0.55、帧间隔 <= 600 ms、
/// 站立 >= 155°、屈膝 <= 105°、各区停留 >= 120 ms、单次全程 550–8000 ms，
/// 配合 `GroupingWindow` 在连续有效静止 4500 ms 后触发待核对建议。
public struct SquatRepEngine: Sendable {
    public struct Config: Sendable, Equatable {
        public let minConfidence: Double
        public let maxFrameGapMs: Int64
        public let standingAngleDegrees: Double
        public let bottomAngleDegrees: Double
        public let zoneDwellMs: Int64
        public let minRepDurationMs: Int64
        public let maxRepDurationMs: Int64
        public let shallowAttemptAngleDegrees: Double
        public let fastRepThresholdMs: Int64
        public let maxBilateralAngleDiffDegrees: Double
        public let kneeValgusMinWidthRatio: Double
        public let cueCooldownMs: Int64

        public init(
            minConfidence: Double = 0.55,
            maxFrameGapMs: Int64 = 600,
            standingAngleDegrees: Double = 155.0,
            bottomAngleDegrees: Double = 105.0,
            zoneDwellMs: Int64 = 120,
            minRepDurationMs: Int64 = 550,
            maxRepDurationMs: Int64 = 8000,
            shallowAttemptAngleDegrees: Double = 140.0,
            fastRepThresholdMs: Int64 = 900,
            maxBilateralAngleDiffDegrees: Double = 18.0,
            kneeValgusMinWidthRatio: Double = 0.78,
            cueCooldownMs: Int64 = 2_500
        ) {
            self.minConfidence = minConfidence
            self.maxFrameGapMs = maxFrameGapMs
            self.standingAngleDegrees = standingAngleDegrees
            self.bottomAngleDegrees = bottomAngleDegrees
            self.zoneDwellMs = zoneDwellMs
            self.minRepDurationMs = minRepDurationMs
            self.maxRepDurationMs = maxRepDurationMs
            self.shallowAttemptAngleDegrees = shallowAttemptAngleDegrees
            self.fastRepThresholdMs = fastRepThresholdMs
            self.maxBilateralAngleDiffDegrees = maxBilateralAngleDiffDegrees
            self.kneeValgusMinWidthRatio = kneeValgusMinWidthRatio
            self.cueCooldownMs = cueCooldownMs
        }
    }

    private enum Side: Sendable { case left, right }

    private enum Phase: Sendable {
        case calibrating(standingSinceMs: Int64?)
        case standing
        case descending(repStartMs: Int64)
        case bottom(repStartMs: Int64, bottomSinceMs: Int64, dwelled: Bool)
        case ascending(repStartMs: Int64, standingSinceMs: Int64?)
    }

    public let config: Config
    public private(set) var completedReps: Int = 0
    /// 最近一帧通过冷却与不适门控的深蹲纠偏提示（无触发时为 `nil`）。
    public private(set) var latestCue: CoachingCue?
    /// 已完成各次深蹲的逐次复盘摘要（含节奏耗时与该次触发的纠偏标签）。
    public private(set) var repSummaries: [RepEvaluationSummary] = []

    private var phase: Phase = .calibrating(standingSinceMs: nil)
    private var lockedSide: Side?
    private var lastTimestampMs: Int64?
    private var groupingWindow = GroupingWindow()
    private var cuePolicy: CoachingCuePolicy
    private var currentAttemptMinAngle: Double = 180.0
    private var currentBottomMs: Int64?
    private var currentRepCues: [CoachingCueID] = []

    public init(config: Config = Config()) {
        self.config = config
        self.cuePolicy = CoachingCuePolicy(cooldownMs: config.cueCooldownMs)
    }

    public mutating func setUserReportedDiscomfort(_ discomfort: Bool) {
        cuePolicy.setUserReportedDiscomfort(discomfort)
        if discomfort {
            latestCue = nil
        }
    }

    public mutating func reset() {
        completedReps = 0
        latestCue = nil
        repSummaries = []
        phase = .calibrating(standingSinceMs: nil)
        lockedSide = nil
        lastTimestampMs = nil
        groupingWindow.reset()
        cuePolicy.reset()
        resetAttemptTracking()
    }

    /// 退出「待核对」并继续本组：保留已完成次数，清除半次、旧帧时间戳与静止计时，恢复前重新校准。
    public mutating func resumeAfterReview() {
        latestCue = nil
        phase = .calibrating(standingSinceMs: nil)
        lockedSide = nil
        lastTimestampMs = nil
        groupingWindow.reset()
        resetAttemptTracking()
    }

    /// 外部中断（如相机被系统抢占、来电或退回后台）：丢弃未完成半次并重置静止窗口，保留已完成次数。
    public mutating func interrupt() {
        latestCue = nil
        phase = .calibrating(standingSinceMs: nil)
        lockedSide = nil
        lastTimestampMs = nil
        groupingWindow.reset()
        resetAttemptTracking()
    }

    private mutating func resetAttemptTracking() {
        currentAttemptMinAngle = 180.0
        currentBottomMs = nil
        currentRepCues = []
    }

    private mutating func emitCue(_ cueID: CoachingCueID, side: String, evidence: String, at ts: Int64) {
        if !currentRepCues.contains(cueID) {
            currentRepCues.append(cueID)
        }
        let candidate = CoachingCue(
            cueID: cueID,
            side: side,
            repIndex: completedReps + 1,
            evidence: evidence,
            issuedAtMs: ts
        )
        if let admitted = cuePolicy.admit(candidate) {
            latestCue = admitted
        }
    }

    private mutating func evaluateBilateralForm(frame: PoseFrame2D, activeAngle: Double, at ts: Int64) {
        guard let left = frame.left, let right = frame.right,
              left.minimumConfidence >= config.minConfidence,
              right.minimumConfidence >= config.minConfidence,
              let leftAngle = left.kneeAngleDegrees(),
              let rightAngle = right.kneeAngleDegrees() else {
            return
        }
        // 1. 膝盖内扣检查（双侧正面/半正视角下蹲中段，双膝横向间距明显小于双踝间距）
        if min(leftAngle, rightAngle) <= 135.0 {
            let ankleSpan = abs(left.ankle.x - right.ankle.x)
            let kneeSpan = abs(left.knee.x - right.knee.x)
            if ankleSpan >= 0.08, kneeSpan < ankleSpan * config.kneeValgusMinWidthRatio {
                let ratioPct = Int((kneeSpan / ankleSpan * 100.0).rounded())
                emitCue(.squatKneeInward, side: "bilateral", evidence: "knee_ankle_ratio_\(ratioPct)pct", at: ts)
                return
            }
        }
        // 2. 双腿发力不对称（下蹲过程中左右膝角偏差 >= 18°）
        if activeAngle < config.standingAngleDegrees - 10.0 {
            let diff = abs(leftAngle - rightAngle)
            if diff >= config.maxBilateralAngleDiffDegrees {
                emitCue(.squatAsymmetry, side: "bilateral", evidence: "knee_diff_\(Int(diff.rounded()))deg", at: ts)
            }
        }
    }

    public mutating func process(_ frame: PoseFrame2D) -> RepEngineUpdate {
        latestCue = nil
        let ts = frame.timestampMs
        if let previous = lastTimestampMs {
            if ts < previous {
                return pause(reason: "clockJump", at: ts)
            }
            if ts - previous > config.maxFrameGapMs {
                return pause(reason: "trackingLost", at: ts)
            }
        }
        guard ts >= 0 else {
            return pause(reason: "clockJump", at: ts)
        }

        if frame.personCount == 0 {
            return pause(reason: "noPerson", at: ts)
        }
        if frame.personCount > 1 {
            return pause(reason: "multiplePeople", at: ts)
        }

        guard let selected = selectLandmarks(from: frame),
              selected.minimumConfidence >= config.minConfidence,
              let angle = selected.kneeAngleDegrees() else {
            return pause(reason: "lowConfidence", at: ts)
        }

        lastTimestampMs = ts

        switch phase {
        case .calibrating(let standingSince):
            if angle >= config.standingAngleDegrees {
                if let since = standingSince {
                    if ts - since >= config.zoneDwellMs {
                        phase = .standing
                        if completedReps > 0 && groupingWindow.update(.still, at: ts) {
                            return .suggestReview(completed: completedReps)
                        }
                        return .counting(completedReps)
                    }
                } else {
                    phase = .calibrating(standingSinceMs: ts)
                }
            } else {
                phase = .calibrating(standingSinceMs: nil)
            }
            return .calibrating

        case .standing:
            if angle < config.standingAngleDegrees {
                resetAttemptTracking()
                currentAttemptMinAngle = angle
                phase = .descending(repStartMs: ts)
                _ = groupingWindow.update(.moving, at: ts)
                return .counting(completedReps)
            }
            if completedReps > 0 && groupingWindow.update(.still, at: ts) {
                return .suggestReview(completed: completedReps)
            }
            return .counting(completedReps)

        case .descending(let repStart):
            _ = groupingWindow.update(.moving, at: ts)
            currentAttemptMinAngle = min(currentAttemptMinAngle, angle)
            evaluateBilateralForm(frame: frame, activeAngle: angle, at: ts)
            if angle <= config.bottomAngleDegrees {
                currentBottomMs = ts
                phase = .bottom(repStartMs: repStart, bottomSinceMs: ts, dwelled: config.zoneDwellMs == 0)
            } else if angle >= config.standingAngleDegrees {
                // 未达最低点即站起：若已明显下蹲（<= 140°）则触发深度不足纠偏提示，仍不计次
                if currentAttemptMinAngle <= config.shallowAttemptAngleDegrees {
                    let sideLabel = lockedSide == .right ? "right" : "left"
                    emitCue(
                        .squatShallowDepth,
                        side: sideLabel,
                        evidence: "min_knee_\(Int(currentAttemptMinAngle.rounded()))deg",
                        at: ts
                    )
                }
                resetAttemptTracking()
                phase = .standing
            }
            return .counting(completedReps)

        case .bottom(let repStart, let bottomSince, let dwelled):
            _ = groupingWindow.update(.moving, at: ts)
            currentAttemptMinAngle = min(currentAttemptMinAngle, angle)
            evaluateBilateralForm(frame: frame, activeAngle: angle, at: ts)
            if angle <= config.bottomAngleDegrees {
                let reached = dwelled || (ts - bottomSince >= config.zoneDwellMs)
                phase = .bottom(repStartMs: repStart, bottomSinceMs: bottomSince, dwelled: reached)
            } else if dwelled {
                currentBottomMs = currentBottomMs ?? bottomSince
                let standingStart = angle >= config.standingAngleDegrees ? ts : nil
                phase = .ascending(repStartMs: repStart, standingSinceMs: standingStart)
            } else {
                // 底部停留不足 120 ms 即回弹：继续视为下降/未达有效底位
                phase = .descending(repStartMs: repStart)
            }
            return .counting(completedReps)

        case .ascending(let repStart, let standingSince):
            evaluateBilateralForm(frame: frame, activeAngle: angle, at: ts)
            if angle >= config.standingAngleDegrees {
                if let since = standingSince {
                    if ts - since >= config.zoneDwellMs {
                        let duration = ts - repStart
                        phase = .standing
                        if duration >= config.minRepDurationMs && duration <= config.maxRepDurationMs {
                            if duration < config.fastRepThresholdMs {
                                let sideLabel = lockedSide == .right ? "right" : "left"
                                emitCue(.squatTooFast, side: sideLabel, evidence: "rep_\(duration)ms", at: ts)
                            }
                            completedReps += 1
                            let bottomMark = currentBottomMs ?? (repStart + duration / 2)
                            repSummaries.append(
                                RepEvaluationSummary(
                                    repIndex: completedReps,
                                    startMs: repStart,
                                    peakMs: bottomMark,
                                    endMs: ts,
                                    concentricMs: max(0, ts - bottomMark),
                                    eccentricMs: max(0, bottomMark - repStart),
                                    triggeredCues: currentRepCues,
                                    concentricVelocityMPS: nil
                                )
                            )
                            _ = groupingWindow.update(.completedRep, at: ts)
                        } else {
                            _ = groupingWindow.update(.moving, at: ts)
                        }
                        resetAttemptTracking()
                        return .counting(completedReps)
                    }
                } else {
                    phase = .ascending(repStartMs: repStart, standingSinceMs: ts)
                }
                _ = groupingWindow.update(.moving, at: ts)
            } else if angle <= config.bottomAngleDegrees {
                phase = .bottom(repStartMs: repStart, bottomSinceMs: ts, dwelled: true)
                _ = groupingWindow.update(.moving, at: ts)
            } else {
                phase = .ascending(repStartMs: repStart, standingSinceMs: nil)
                _ = groupingWindow.update(.moving, at: ts)
            }
            return .counting(completedReps)
        }
    }

    private mutating func pause(reason: String, at ts: Int64) -> RepEngineUpdate {
        phase = .calibrating(standingSinceMs: nil)
        lockedSide = nil
        if ts >= (lastTimestampMs ?? 0) {
            lastTimestampMs = ts
        }
        _ = groupingWindow.update(.signalLost, at: ts)
        return .paused(completed: completedReps, reason: reason)
    }

    private mutating func selectLandmarks(from frame: PoseFrame2D) -> LegLandmarks2D? {
        if let side = lockedSide {
            switch side {
            case .left:
                if let left = frame.left, left.minimumConfidence >= config.minConfidence {
                    return left
                }
            case .right:
                if let right = frame.right, right.minimumConfidence >= config.minConfidence {
                    return right
                }
            }
            return nil
        }

        switch (frame.left, frame.right) {
        case (let left?, let right?):
            if left.minimumConfidence >= right.minimumConfidence {
                if left.minimumConfidence >= config.minConfidence {
                    lockedSide = .left
                    return left
                }
            } else if right.minimumConfidence >= config.minConfidence {
                lockedSide = .right
                return right
            }
            return nil
        case (let left?, nil):
            guard left.minimumConfidence >= config.minConfidence else { return nil }
            lockedSide = .left
            return left
        case (nil, let right?):
            guard right.minimumConfidence >= config.minConfidence else { return nil }
            lockedSide = .right
            return right
        case (nil, nil):
            return nil
        }
    }
}
