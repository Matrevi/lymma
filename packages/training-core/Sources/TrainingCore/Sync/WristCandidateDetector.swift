import Foundation

/// 首批支持表端独练校准同侧候选计次的 4 个哑铃动作（对齐 `docs/specs/exercise-rules-v1.md`）。
public enum SupportedWatchCandidateExercise: String, Codable, Sendable, Equatable, CaseIterable {
    case single_arm_dumbbell_row
    case dumbbell_lateral_raise
    case dumbbell_bench_press
    case dumbbell_bicep_curl

    public var displayName: String {
        switch self {
        case .single_arm_dumbbell_row:
            return "单臂哑铃划船"
        case .dumbbell_lateral_raise:
            return "哑铃侧平举"
        case .dumbbell_bench_press:
            return "哑铃卧推"
        case .dumbbell_bicep_curl:
            return "哑铃弯举"
        }
    }
}

/// 手表端实时同侧候选计次预览摘要。仅用于待核对预览，绝不自动入账或触发正式休息。
public struct WatchRepCandidateSummary: Codable, Sendable, Equatable {
    public let exerciseID: String
    public let candidateReps: Int
    public let isCalibrated: Bool
    public let isPendingReview: Bool
    public let stillnessSeconds: Double
    public let cadenceSecondsPerRep: Double?
    public let wearSide: WearWristSide
    public let hasGaps: Bool

    public init(
        exerciseID: String,
        candidateReps: Int,
        isCalibrated: Bool,
        isPendingReview: Bool,
        stillnessSeconds: Double,
        cadenceSecondsPerRep: Double?,
        wearSide: WearWristSide,
        hasGaps: Bool
    ) {
        self.exerciseID = exerciseID
        self.candidateReps = max(0, candidateReps)
        self.isCalibrated = isCalibrated
        self.isPendingReview = isPendingReview
        self.stillnessSeconds = max(0, stillnessSeconds)
        self.cadenceSecondsPerRep = cadenceSecondsPerRep
        self.wearSide = wearSide
        self.hasGaps = hasGaps
    }
}

/// 经独立隔离通道 `transferUserInfo["lymmaSegment"]` 上报手机的腕部组级候选摘要。
/// 仅供手机端待核对复盘参考，严禁自动写入日记、严禁触发正式休息、严禁与相机次数相加。
public struct MotionSegmentSummary: Codable, Sendable, Equatable {
    public static let currentSchema = 1

    public let schema: Int
    public let eventID: UUID
    public let sessionID: UUID
    public let exerciseID: String
    public let wearSide: WearWristSide
    public let startedElapsedMs: Int64
    public let endedElapsedMs: Int64
    public let validSampleRatio: Double
    public let candidateReps: Int
    public let peakAngularVelocityDegPerSec: Double
    public let meanTempoSeconds: Double?
    public let hasGaps: Bool
    public let recordedAtUTC: Date

    private enum CodingKeys: String, CodingKey {
        case schema
        case eventID
        case sessionID
        case exerciseID
        case wearSide
        case startedElapsedMs
        case endedElapsedMs
        case validSampleRatio
        case candidateReps
        case peakAngularVelocityDegPerSec
        case meanTempoSeconds
        case hasGaps
        case recordedAtUTC
    }

    public init(
        schema: Int = MotionSegmentSummary.currentSchema,
        eventID: UUID = UUID(),
        sessionID: UUID,
        exerciseID: String,
        wearSide: WearWristSide,
        startedElapsedMs: Int64,
        endedElapsedMs: Int64,
        validSampleRatio: Double,
        candidateReps: Int,
        peakAngularVelocityDegPerSec: Double,
        meanTempoSeconds: Double?,
        hasGaps: Bool,
        recordedAtUTC: Date
    ) {
        self.schema = schema
        self.eventID = eventID
        self.sessionID = sessionID
        self.exerciseID = exerciseID
        self.wearSide = wearSide
        self.startedElapsedMs = startedElapsedMs
        self.endedElapsedMs = endedElapsedMs
        self.validSampleRatio = validSampleRatio
        self.candidateReps = candidateReps
        self.peakAngularVelocityDegPerSec = peakAngularVelocityDegPerSec
        self.meanTempoSeconds = meanTempoSeconds
        self.hasGaps = hasGaps
        self.recordedAtUTC = StrictISO8601.truncateToWholeSecond(recordedAtUTC)
    }

    private var isStructurallyValid: Bool {
        guard schema == Self.currentSchema,
              candidateReps >= 0,
              startedElapsedMs >= 0,
              endedElapsedMs >= startedElapsedMs,
              validSampleRatio.isFinite,
              (0.0...1.0).contains(validSampleRatio),
              peakAngularVelocityDegPerSec.isFinite,
              peakAngularVelocityDegPerSec >= 0,
              !exerciseID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return false
        }
        if let meanTempoSeconds {
            guard meanTempoSeconds.isFinite, meanTempoSeconds > 0 else {
                return false
            }
        }
        return true
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let schema = try container.decode(Int.self, forKey: .schema)
        let eventID = try container.decode(UUID.self, forKey: .eventID)
        let sessionID = try container.decode(UUID.self, forKey: .sessionID)
        let exerciseID = try container.decode(String.self, forKey: .exerciseID)
        let wearSide = try container.decode(WearWristSide.self, forKey: .wearSide)
        let startedElapsedMs = try container.decode(Int64.self, forKey: .startedElapsedMs)
        let endedElapsedMs = try container.decode(Int64.self, forKey: .endedElapsedMs)
        let validSampleRatio = try container.decode(Double.self, forKey: .validSampleRatio)
        let candidateReps = try container.decode(Int.self, forKey: .candidateReps)
        let peakAngularVelocityDegPerSec = try container.decode(Double.self, forKey: .peakAngularVelocityDegPerSec)
        let meanTempoSeconds = try container.decodeIfPresent(Double.self, forKey: .meanTempoSeconds)
        let hasGaps = try container.decode(Bool.self, forKey: .hasGaps)
        let recordedAtText = try container.decode(String.self, forKey: .recordedAtUTC)

        guard let recordedAtUTC = StrictISO8601.parse(recordedAtText) else {
            throw TrainingFailure.invalidInput
        }

        let summary = MotionSegmentSummary(
            schema: schema,
            eventID: eventID,
            sessionID: sessionID,
            exerciseID: exerciseID,
            wearSide: wearSide,
            startedElapsedMs: startedElapsedMs,
            endedElapsedMs: endedElapsedMs,
            validSampleRatio: validSampleRatio,
            candidateReps: candidateReps,
            peakAngularVelocityDegPerSec: peakAngularVelocityDegPerSec,
            meanTempoSeconds: meanTempoSeconds,
            hasGaps: hasGaps,
            recordedAtUTC: recordedAtUTC
        )
        guard summary.isStructurallyValid else {
            throw TrainingFailure.invalidInput
        }
        self = summary
    }

    public func encode(to encoder: any Encoder) throws {
        guard isStructurallyValid else {
            throw TrainingFailure.invalidInput
        }
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schema, forKey: .schema)
        try container.encode(eventID, forKey: .eventID)
        try container.encode(sessionID, forKey: .sessionID)
        try container.encode(exerciseID, forKey: .exerciseID)
        try container.encode(wearSide, forKey: .wearSide)
        try container.encode(startedElapsedMs, forKey: .startedElapsedMs)
        try container.encode(endedElapsedMs, forKey: .endedElapsedMs)
        try container.encode(validSampleRatio, forKey: .validSampleRatio)
        try container.encode(candidateReps, forKey: .candidateReps)
        try container.encode(peakAngularVelocityDegPerSec, forKey: .peakAngularVelocityDegPerSec)
        try container.encodeIfPresent(meanTempoSeconds, forKey: .meanTempoSeconds)
        try container.encode(hasGaps, forKey: .hasGaps)
        try container.encode(StrictISO8601.format(recordedAtUTC), forKey: .recordedAtUTC)
    }

    public func encoded() throws -> Data {
        guard isStructurallyValid else {
            throw TrainingFailure.invalidInput
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    public static func decode(_ data: Data) throws -> Self {
        let decoder = JSONDecoder()
        do {
            return try decoder.decode(Self.self, from: data)
        } catch {
            throw TrainingFailure.invalidInput
        }
    }
}

/// 表端独练校准同侧候选计次检测器。
///
/// 设计约束：
/// - 严格基于逐样本实际 `dt = Double(monotonicMs - prevMs) / 1000.0`，不假设固定 `1/fs`；
/// - 须累计至少 15 个重力模长位于 `0.75...1.25 g` 的有效样本完成中立校准后才开始计次；
/// - 遇到 `dt <= 0` 或 `dt > 0.15 s` 缺口时标记 `hasGaps = true`、丢弃半次动作并通知 `GroupingWindow.signalLost`，绝不插值；
/// - 连续有效静止满 `4.50 s` 仅产出待核对预览，不构成确认保存或正式休息。
public struct WristCandidateDetector: Sendable {
    public static let requiredCalibrationSamples = 15
    public static let minGravityNormG: Double = 0.75
    public static let maxGravityNormG: Double = 1.25
    public static let maxSampleGapSeconds: Double = 0.15

    public static let stillAngularSpeedDegPerSec: Double = 22.0
    public static let stillUserAccelG: Double = 0.08
    public static let enterAngularSpeedDegPerSec: Double = 35.0
    public static let enterUserAccelG: Double = 0.16

    public static let minHalfCycleSeconds: Double = 0.30
    public static let minRepDurationSeconds: Double = 0.80
    public static let maxRepDurationSeconds: Double = 8.00
    public static let maxHalfCycleHoldSeconds: Double = 3.00

    private static let minRotationExcursionDeg: Double = 18.0
    private static let minAccelExcursionGS: Double = 0.06

    private enum Channel: Sendable {
        case rotation
        case acceleration

        var reversalThreshold: Double {
            switch self {
            case .rotation: return WristCandidateDetector.stillAngularSpeedDegPerSec
            case .acceleration: return WristCandidateDetector.stillUserAccelG
            }
        }

        var minHalfExcursion: Double {
            switch self {
            case .rotation: return WristCandidateDetector.minRotationExcursionDeg
            case .acceleration: return WristCandidateDetector.minAccelExcursionGS
            }
        }
    }

    private struct Axis3: Sendable {
        let x: Double
        let y: Double
        let z: Double

        func dot(_ vx: Double, _ vy: Double, _ vz: Double) -> Double {
            x * vx + y * vy + z * vz
        }
    }

    private enum StrokeState: Sendable {
        case idle
        case concentric(
            channel: Channel,
            axis: Axis3,
            repStartMs: Int64,
            activeDuration: Double,
            excursion: Double,
            holdDuration: Double,
            lastPositiveMs: Int64,
            zeroCrossMs: Int64?
        )
        case eccentric(
            channel: Channel,
            axis: Axis3,
            repStartMs: Int64,
            concentricExcursion: Double,
            activeDuration: Double,
            excursion: Double,
            holdDuration: Double
        )
    }

    public let exerciseID: String
    public let wearSide: WearWristSide

    private var calibrationSampleCount = 0
    private var isCalibrated = false
    private var candidateReps = 0
    private var repDurations: [Double] = []
    private var strokeState: StrokeState = .idle
    private var motionOnsetMs: Int64?

    private var groupingWindow = GroupingWindow()
    private var stillStartMs: Int64?
    private var isPendingReview = false
    private var stillnessSeconds: Double = 0.0
    private var hasGaps = false

    private var prevSampleMs: Int64?
    private var firstSampleMs: Int64?
    private var lastSampleMs: Int64?
    private var totalSampleCount = 0
    private var validSampleCount = 0
    private var peakAngularVelocityDegPerSec: Double = 0.0

    public init(
        exerciseID: String = SupportedWatchCandidateExercise.dumbbell_bicep_curl.rawValue,
        wearSide: WearWristSide = .unknown
    ) {
        let trimmed = exerciseID.trimmingCharacters(in: .whitespacesAndNewlines)
        self.exerciseID = trimmed.isEmpty ? SupportedWatchCandidateExercise.dumbbell_bicep_curl.rawValue : trimmed
        self.wearSide = wearSide
    }

    public var currentSummary: WatchRepCandidateSummary {
        let meanCadence: Double? = repDurations.isEmpty
            ? nil
            : repDurations.reduce(0.0, +) / Double(repDurations.count)
        return WatchRepCandidateSummary(
            exerciseID: exerciseID,
            candidateReps: candidateReps,
            isCalibrated: isCalibrated,
            isPendingReview: isPendingReview,
            stillnessSeconds: stillnessSeconds,
            cadenceSecondsPerRep: meanCadence,
            wearSide: wearSide,
            hasGaps: hasGaps
        )
    }

    /// 吸收单条腕部采样并返回当前待核对候选摘要。
    @discardableResult
    public mutating func ingest(_ sample: WristMotionSample) -> WatchRepCandidateSummary {
        totalSampleCount += 1

        guard sample.monotonicMs >= 0, sample.isFinite else {
            hasGaps = true
            dropPartialStroke()
            return currentSummary
        }

        let nowMs = sample.monotonicMs
        validSampleCount += 1
        if firstSampleMs == nil {
            firstSampleMs = nowMs
        }
        if let last = lastSampleMs {
            lastSampleMs = max(last, nowMs)
        } else {
            lastSampleMs = nowMs
        }

        let angSpeed = sample.angularSpeedDegPerSec
        peakAngularVelocityDegPerSec = max(peakAngularVelocityDegPerSec, angSpeed)

        let ax = Double(sample.ax)
        let ay = Double(sample.ay)
        let az = Double(sample.az)
        let accelNorm = (ax * ax + ay * ay + az * az).squareRoot()

        // 1. 中立姿态重力校准检查
        if !isCalibrated {
            let g = sample.gravityG
            let gx = Double(g.x)
            let gy = Double(g.y)
            let gz = Double(g.z)
            let gNorm = (gx * gx + gy * gy + gz * gz).squareRoot()
            if gNorm.isFinite && (Self.minGravityNormG...Self.maxGravityNormG).contains(gNorm) {
                calibrationSampleCount += 1
                if calibrationSampleCount >= Self.requiredCalibrationSamples {
                    isCalibrated = true
                }
            }
        }

        // 2. 实际逐样本时间间隔与缺口门控（绝不跨缺口插值）
        let dt: Double
        if let prev = prevSampleMs {
            let rawDt = Double(nowMs - prev) / 1000.0
            if rawDt <= 0 {
                hasGaps = true
                dropPartialStroke()
                isPendingReview = groupingWindow.update(.signalLost, at: nowMs)
                stillStartMs = nil
                stillnessSeconds = 0.0
                return currentSummary
            }
            if rawDt > Self.maxSampleGapSeconds {
                hasGaps = true
                dropPartialStroke()
                isPendingReview = groupingWindow.update(.signalLost, at: nowMs)
                stillStartMs = nil
                stillnessSeconds = 0.0
                prevSampleMs = nowMs
                return currentSummary
            }
            dt = rawDt
            prevSampleMs = nowMs
        } else {
            dt = 0.0
            prevSampleMs = nowMs
        }

        let isStill = angSpeed < Self.stillAngularSpeedDegPerSec && accelNorm < Self.stillUserAccelG
        let isActiveMotion = angSpeed >= Self.enterAngularSpeedDegPerSec || accelNorm >= Self.enterUserAccelG

        var repCompletedThisSample = false

        // 3. 已校准时基于真实 dt 推进往返半周期检测
        if isCalibrated {
            repCompletedThisSample = stepStrokeMachine(
                sample: sample,
                nowMs: nowMs,
                dt: dt,
                angSpeed: angSpeed,
                accelNorm: accelNorm,
                isStill: isStill,
                isActiveMotion: isActiveMotion
            )
        }

        // 4. 更新 GroupingWindow（连续有效静止 4.50 s 出待核对预览）
        if repCompletedThisSample {
            isPendingReview = groupingWindow.update(.completedRep, at: nowMs)
            stillStartMs = nowMs
            stillnessSeconds = 0.0
        } else if isStill {
            isPendingReview = groupingWindow.update(.still, at: nowMs)
            if candidateReps > 0 {
                if stillStartMs == nil {
                    stillStartMs = nowMs
                }
                stillnessSeconds = max(0.0, Double(nowMs - (stillStartMs ?? nowMs)) / 1000.0)
            } else {
                stillStartMs = nil
                stillnessSeconds = 0.0
            }
        } else {
            isPendingReview = groupingWindow.update(.moving, at: nowMs)
            stillStartMs = nil
            stillnessSeconds = 0.0
        }

        return currentSummary
    }

    /// 暂停或信号中断时调用：丢弃未完成半次并重置静止计时窗口，但保留已完成候选次数。
    public mutating func markSignalInterrupted(at monotonicMs: Int64) {
        hasGaps = true
        dropPartialStroke()
        let clampedMs = max(0, monotonicMs)
        isPendingReview = groupingWindow.update(.signalLost, at: clampedMs)
        stillStartMs = nil
        stillnessSeconds = 0.0
        if let prev = prevSampleMs {
            prevSampleMs = max(prev, clampedMs)
        } else {
            prevSampleMs = clampedMs
        }
    }

    /// 为下一组清空本组候选次数、静止窗口与统计，保留已完成的中立姿态校准状态。
    public mutating func resetForNextSet() {
        candidateReps = 0
        repDurations.removeAll(keepingCapacity: true)
        dropPartialStroke()
        groupingWindow.reset()
        stillStartMs = nil
        isPendingReview = false
        stillnessSeconds = 0.0
        hasGaps = false
        prevSampleMs = nil
        firstSampleMs = nil
        lastSampleMs = nil
        totalSampleCount = 0
        validSampleCount = 0
        peakAngularVelocityDegPerSec = 0.0
    }

    /// 汇总当前组的腕部候选片段摘要，用于经 `transferUserInfo["lymmaSegment"]` 上报复盘。
    public mutating func finalizeSegment(
        sessionID: UUID,
        eventID: UUID = UUID(),
        recordedAtUTC: Date
    ) -> MotionSegmentSummary? {
        dropPartialStroke()
        guard totalSampleCount > 0,
              let started = firstSampleMs,
              let ended = lastSampleMs else {
            return nil
        }
        let ratio = min(1.0, max(0.0, Double(validSampleCount) / Double(totalSampleCount)))
        let meanTempo: Double? = repDurations.isEmpty
            ? nil
            : repDurations.reduce(0.0, +) / Double(repDurations.count)

        return MotionSegmentSummary(
            schema: MotionSegmentSummary.currentSchema,
            eventID: eventID,
            sessionID: sessionID,
            exerciseID: exerciseID,
            wearSide: wearSide,
            startedElapsedMs: started,
            endedElapsedMs: max(started, ended),
            validSampleRatio: ratio,
            candidateReps: candidateReps,
            peakAngularVelocityDegPerSec: peakAngularVelocityDegPerSec,
            meanTempoSeconds: meanTempo,
            hasGaps: hasGaps,
            recordedAtUTC: recordedAtUTC
        )
    }

    // MARK: - Private Stroke State Machine

    private mutating func dropPartialStroke() {
        strokeState = .idle
        motionOnsetMs = nil
    }

    private func selectChannelAndAxis(
        sample: WristMotionSample,
        angSpeed: Double,
        accelNorm: Double
    ) -> (Channel, Axis3)? {
        if angSpeed >= Self.enterAngularSpeedDegPerSec, angSpeed > 0 {
            let axis = Axis3(
                x: Double(sample.rx) / angSpeed,
                y: Double(sample.ry) / angSpeed,
                z: Double(sample.rz) / angSpeed
            )
            return (.rotation, axis)
        }
        if accelNorm >= Self.enterUserAccelG, accelNorm > 0 {
            let axis = Axis3(
                x: Double(sample.ax) / accelNorm,
                y: Double(sample.ay) / accelNorm,
                z: Double(sample.az) / accelNorm
            )
            return (.acceleration, axis)
        }
        return nil
    }

    private func projectedSignal(
        for sample: WristMotionSample,
        channel: Channel,
        axis: Axis3
    ) -> Double {
        switch channel {
        case .rotation:
            return axis.dot(Double(sample.rx), Double(sample.ry), Double(sample.rz))
        case .acceleration:
            return axis.dot(Double(sample.ax), Double(sample.ay), Double(sample.az))
        }
    }

    private mutating func startConcentric(
        sample: WristMotionSample,
        nowMs: Int64,
        dt: Double,
        angSpeed: Double,
        accelNorm: Double
    ) {
        guard let (channel, axis) = selectChannelAndAxis(
            sample: sample,
            angSpeed: angSpeed,
            accelNorm: accelNorm
        ) else {
            strokeState = .idle
            return
        }
        let onset = motionOnsetMs ?? nowMs
        let initialActiveDt = max(dt, min(Self.maxSampleGapSeconds, Double(nowMs - onset) / 1000.0))
        let v = projectedSignal(for: sample, channel: channel, axis: axis)
        strokeState = .concentric(
            channel: channel,
            axis: axis,
            repStartMs: onset,
            activeDuration: initialActiveDt,
            excursion: max(0.0, v) * dt,
            holdDuration: 0.0,
            lastPositiveMs: nowMs,
            zeroCrossMs: nil
        )
        motionOnsetMs = nil
    }

    private mutating func stepStrokeMachine(
        sample: WristMotionSample,
        nowMs: Int64,
        dt: Double,
        angSpeed: Double,
        accelNorm: Double,
        isStill: Bool,
        isActiveMotion: Bool
    ) -> Bool {
        switch strokeState {
        case .idle:
            if isStill {
                motionOnsetMs = nil
            } else {
                if motionOnsetMs == nil {
                    motionOnsetMs = nowMs
                }
                if isActiveMotion {
                    startConcentric(
                        sample: sample,
                        nowMs: nowMs,
                        dt: dt,
                        angSpeed: angSpeed,
                        accelNorm: accelNorm
                    )
                }
            }
            return false

        case let .concentric(channel, axis, repStartMs, activeDuration, excursion, holdDuration, lastPositiveMs, zeroCrossMs):
            let totalElapsed = Double(nowMs - repStartMs) / 1000.0
            if totalElapsed > Self.maxRepDurationSeconds {
                dropPartialStroke()
                return false
            }

            let v = projectedSignal(for: sample, channel: channel, axis: axis)
            let reversal = channel.reversalThreshold

            if v <= -reversal {
                // 主方向反转，检查前半程是否满足最小时长与最小幅值积分
                if activeDuration >= Self.minHalfCycleSeconds && excursion >= channel.minHalfExcursion {
                    let eccOrigin = zeroCrossMs ?? lastPositiveMs
                    let initialEccDuration = max(
                        dt,
                        min(Self.maxSampleGapSeconds, Double(nowMs - eccOrigin) / 1000.0)
                    )
                    strokeState = .eccentric(
                        channel: channel,
                        axis: axis,
                        repStartMs: repStartMs,
                        concentricExcursion: excursion,
                        activeDuration: initialEccDuration,
                        excursion: (-v) * dt,
                        holdDuration: 0.0
                    )
                } else {
                    // 短暂抖动，丢弃前半程；若反向本身已达到起搏阈值，则以新方向重开前半程
                    dropPartialStroke()
                    if isActiveMotion {
                        motionOnsetMs = nowMs
                        startConcentric(
                            sample: sample,
                            nowMs: nowMs,
                            dt: dt,
                            angSpeed: angSpeed,
                            accelNorm: accelNorm
                        )
                    }
                }
                return false
            }

            var nextActive = activeDuration
            var nextExcursion = excursion
            var nextHold = holdDuration
            var nextLastPositive = lastPositiveMs
            var nextZeroCross = zeroCrossMs

            if v > 0 {
                nextActive += dt
                nextExcursion += v * dt
                nextLastPositive = nowMs
                nextZeroCross = nil
                if v >= reversal {
                    nextHold = 0.0
                } else {
                    nextHold += dt
                }
            } else {
                if nextZeroCross == nil {
                    nextZeroCross = nowMs
                }
                nextHold += dt
            }

            if nextHold > Self.maxHalfCycleHoldSeconds {
                dropPartialStroke()
                return false
            }

            strokeState = .concentric(
                channel: channel,
                axis: axis,
                repStartMs: repStartMs,
                activeDuration: nextActive,
                excursion: nextExcursion,
                holdDuration: nextHold,
                lastPositiveMs: nextLastPositive,
                zeroCrossMs: nextZeroCross
            )
            return false

        case let .eccentric(channel, axis, repStartMs, concentricExcursion, activeDuration, excursion, holdDuration):
            let totalElapsed = Double(nowMs - repStartMs) / 1000.0
            if totalElapsed > Self.maxRepDurationSeconds {
                dropPartialStroke()
                return false
            }

            let v = projectedSignal(for: sample, channel: channel, axis: axis)
            let reversal = channel.reversalThreshold
            let requiredReturnExcursion = max(channel.minHalfExcursion, concentricExcursion * 0.35)

            var nextActive = activeDuration
            var nextExcursion = excursion
            var nextHold = holdDuration

            if v < 0 {
                nextActive += dt
                nextExcursion += (-v) * dt
            }

            // 情形 A：回程后回到静止（常为末次或单次结束）
            if isStill {
                if nextActive >= Self.minHalfCycleSeconds && nextExcursion >= requiredReturnExcursion {
                    let completed = tryCommitRep(totalDuration: totalElapsed)
                    dropPartialStroke()
                    return completed
                }
                nextHold += dt
                if nextHold > Self.maxHalfCycleHoldSeconds {
                    dropPartialStroke()
                    return false
                }
                strokeState = .eccentric(
                    channel: channel,
                    axis: axis,
                    repStartMs: repStartMs,
                    concentricExcursion: concentricExcursion,
                    activeDuration: nextActive,
                    excursion: nextExcursion,
                    holdDuration: nextHold
                )
                return false
            }

            // 情形 B：回程直接反转进入下一次动作（连续多周期运动）
            if v >= reversal {
                let completed: Bool
                if nextActive >= Self.minHalfCycleSeconds && nextExcursion >= requiredReturnExcursion {
                    completed = tryCommitRep(totalDuration: totalElapsed)
                } else {
                    completed = false
                }
                dropPartialStroke()
                motionOnsetMs = nowMs
                if isActiveMotion {
                    startConcentric(
                        sample: sample,
                        nowMs: nowMs,
                        dt: dt,
                        angSpeed: angSpeed,
                        accelNorm: accelNorm
                    )
                }
                return completed
            }

            if v <= -reversal {
                nextHold = 0.0
            } else {
                nextHold += dt
                if nextHold > Self.maxHalfCycleHoldSeconds {
                    dropPartialStroke()
                    return false
                }
            }

            strokeState = .eccentric(
                channel: channel,
                axis: axis,
                repStartMs: repStartMs,
                concentricExcursion: concentricExcursion,
                activeDuration: nextActive,
                excursion: nextExcursion,
                holdDuration: nextHold
            )
            return false
        }
    }

    private mutating func tryCommitRep(totalDuration: Double) -> Bool {
        guard totalDuration >= Self.minRepDurationSeconds,
              totalDuration <= Self.maxRepDurationSeconds else {
            return false
        }
        candidateReps += 1
        repDurations.append(totalDuration)
        return true
    }
}

/// 用户显式触发的确定性 `.mtrace.jsonl` 轨迹导出编码器。
/// 原始腕部流默认不自动落盘，仅在主动导出时以排序键 JSONL 生成供回放与离线标定。
public enum MTraceExporter {
    private struct Units: Encodable {
        let angularVelocity: String
        let time: String
        let userAcceleration: String
    }

    private struct HeaderRecord: Encodable {
        let exerciseID: String
        let format: String
        let ruleVersion: Int
        let sessionID: UUID
        let summary: WatchRepCandidateSummary?
        let units: Units
        let wearSide: WearWristSide
    }

    private struct SampleRecord: Encodable {
        let angularSpeedDegPerSec: Double?
        let monotonicMs: Int64
        let phase: String
        let source: String
        let userAccelNormG: Double?
        let valid: Bool
        let wearSide: WearWristSide
    }

    public static func encodeJSONL(
        sessionID: UUID,
        exerciseID: String,
        wearSide: WearWristSide,
        samples: [WristMotionSample],
        summary: WatchRepCandidateSummary?
    ) throws -> Data {
        let trimmedExerciseID = exerciseID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedExerciseID.isEmpty else {
            throw TrainingFailure.invalidInput
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]

        let header = HeaderRecord(
            exerciseID: trimmedExerciseID,
            format: "mtrace-v1",
            ruleVersion: 1,
            sessionID: sessionID,
            summary: summary,
            units: Units(
                angularVelocity: "deg/s",
                time: "ms",
                userAcceleration: "g"
            ),
            wearSide: wearSide
        )

        var lines: [String] = []
        lines.reserveCapacity(1 + samples.count)

        let headerData = try encoder.encode(header)
        guard let headerLine = String(data: headerData, encoding: .utf8) else {
            throw TrainingFailure.invalidInput
        }
        lines.append(headerLine)

        for sample in samples {
            let valid = sample.monotonicMs >= 0 && sample.isFinite
            let record: SampleRecord
            if valid {
                let angSpeed = sample.angularSpeedDegPerSec
                let ax = Double(sample.ax)
                let ay = Double(sample.ay)
                let az = Double(sample.az)
                let accelNorm = (ax * ax + ay * ay + az * az).squareRoot()
                let isStill = angSpeed < WristCandidateDetector.stillAngularSpeedDegPerSec
                    && accelNorm < WristCandidateDetector.stillUserAccelG
                record = SampleRecord(
                    angularSpeedDegPerSec: angSpeed,
                    monotonicMs: sample.monotonicMs,
                    phase: isStill ? "still" : "active",
                    source: "watch",
                    userAccelNormG: accelNorm,
                    valid: true,
                    wearSide: wearSide
                )
            } else {
                record = SampleRecord(
                    angularSpeedDegPerSec: nil,
                    monotonicMs: sample.monotonicMs,
                    phase: "invalid",
                    source: "watch",
                    userAccelNormG: nil,
                    valid: false,
                    wearSide: wearSide
                )
            }

            let sampleData = try encoder.encode(record)
            guard let sampleLine = String(data: sampleData, encoding: .utf8) else {
                throw TrainingFailure.invalidInput
            }
            lines.append(sampleLine)
        }

        return Data(lines.joined(separator: "\n").utf8)
    }
}
