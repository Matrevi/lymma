import Foundation

/// 动作工作侧（前后摄切换不得翻转用户左右侧语义）。
public enum WorkingSide: String, Codable, Sendable, Equatable {
    case left
    case right
    case bilateral
}

/// 单侧上肢三关键点（肩、肘、腕，坐标系 y 向上增大，与 Vision 归一化坐标一致）。
public struct ArmLandmarks2D: Sendable, Codable, Equatable {
    public let shoulder: PosePoint2D
    public let elbow: PosePoint2D
    public let wrist: PosePoint2D

    public init(shoulder: PosePoint2D, elbow: PosePoint2D, wrist: PosePoint2D) {
        self.shoulder = shoulder
        self.elbow = elbow
        self.wrist = wrist
    }

    public var minimumConfidence: Double {
        min(shoulder.confidence, min(elbow.confidence, wrist.confidence))
    }

    /// 肘关节夹角（肩-肘-腕，度）；重合时返回 nil。
    public func elbowAngleDegrees() -> Double? {
        Self.angleDegrees(a: shoulder, vertex: elbow, c: wrist)
    }

    /// 大臂相对竖直向下方向的抬升/前移夹角（度，0° 为自然下垂，90° 为水平）。
    public func upperArmElevationDegrees() -> Double? {
        let vx = elbow.x - shoulder.x
        let vy = elbow.y - shoulder.y
        let len = sqrt(vx * vx + vy * vy)
        guard len >= 1e-4 else { return nil }
        // 向下单位向量 (0, -1)
        let cosTheta = max(-1.0, min(1.0, (-vy) / len))
        return acos(cosTheta) * 180.0 / .pi
    }

    /// 整臂（肩到腕）相对竖直向下的抬升角（度，0° 下垂，90° 与肩平齐）。
    public func shoulderToWristElevationDegrees() -> Double? {
        let vx = wrist.x - shoulder.x
        let vy = wrist.y - shoulder.y
        let len = sqrt(vx * vx + vy * vy)
        guard len >= 1e-4 else { return nil }
        let cosTheta = max(-1.0, min(1.0, (-vy) / len))
        return acos(cosTheta) * 180.0 / .pi
    }

    private static func angleDegrees(a: PosePoint2D, vertex: PosePoint2D, c: PosePoint2D) -> Double? {
        let ux = a.x - vertex.x
        let uy = a.y - vertex.y
        let vx = c.x - vertex.x
        let vy = c.y - vertex.y
        let lenU = sqrt(ux * ux + uy * uy)
        let lenV = sqrt(vx * vx + vy * vy)
        guard lenU >= 1e-4, lenV >= 1e-4 else { return nil }
        let cosTheta = max(-1.0, min(1.0, (ux * vx + uy * vy) / (lenU * lenV)))
        return acos(cosTheta) * 180.0 / .pi
    }
}

/// 躯干可选关键点（缺证据时自动关闭躯干/耸肩纠错）。
public struct TorsoLandmarks2D: Sendable, Codable, Equatable {
    public let leftShoulder: PosePoint2D?
    public let rightShoulder: PosePoint2D?
    public let leftHip: PosePoint2D?
    public let rightHip: PosePoint2D?
    public let leftEar: PosePoint2D?
    public let rightEar: PosePoint2D?

    public init(
        leftShoulder: PosePoint2D? = nil,
        rightShoulder: PosePoint2D? = nil,
        leftHip: PosePoint2D? = nil,
        rightHip: PosePoint2D? = nil,
        leftEar: PosePoint2D? = nil,
        rightEar: PosePoint2D? = nil
    ) {
        self.leftShoulder = leftShoulder
        self.rightShoulder = rightShoulder
        self.leftHip = leftHip
        self.rightHip = rightHip
        self.leftEar = leftEar
        self.rightEar = rightEar
    }

    /// 躯干高度参考（肩中点到髋中点距离），缺关键点返回 nil。
    public func torsoLength(minConfidence: Double) -> Double? {
        guard let shoulderMid = midpoint(leftShoulder, rightShoulder, minConfidence: minConfidence),
              let hipMid = midpoint(leftHip, rightHip, minConfidence: minConfidence) else {
            return nil
        }
        let dx = shoulderMid.x - hipMid.x
        let dy = shoulderMid.y - hipMid.y
        let length = sqrt(dx * dx + dy * dy)
        return length >= 1e-4 ? length : nil
    }

    /// 躯干相对竖直轴的倾斜/后仰角（度），缺关键点返回 nil。
    public func torsoTiltDegrees(minConfidence: Double) -> Double? {
        guard let shoulderMid = midpoint(leftShoulder, rightShoulder, minConfidence: minConfidence),
              let hipMid = midpoint(leftHip, rightHip, minConfidence: minConfidence) else {
            return nil
        }
        let dx = shoulderMid.x - hipMid.x
        let dy = shoulderMid.y - hipMid.y
        let len = sqrt(dx * dx + dy * dy)
        guard len >= 1e-4 else { return nil }
        // 竖直向上单位向量 (0, 1)
        let cosTheta = max(-1.0, min(1.0, dy / len))
        return acos(cosTheta) * 180.0 / .pi
    }

    /// 肩髋水平轴夹角差（估计躯干扭转度），双侧肩髋全可见才返回。
    public func shoulderHipTwistDegrees(minConfidence: Double) -> Double? {
        guard let ls = leftShoulder, let rs = rightShoulder,
              let lh = leftHip, let rh = rightHip,
              ls.confidence >= minConfidence, rs.confidence >= minConfidence,
              lh.confidence >= minConfidence, rh.confidence >= minConfidence else {
            return nil
        }
        let shoulderAngle = atan2(rs.y - ls.y, rs.x - ls.x) * 180.0 / .pi
        let hipAngle = atan2(rh.y - lh.y, rh.x - lh.x) * 180.0 / .pi
        return abs(shoulderAngle - hipAngle)
    }

    /// 平均肩耳垂直距离（用于观察耸肩趋势），缺耳/肩关键点返回 nil。
    public func shoulderEarVerticalDistance(minConfidence: Double) -> Double? {
        var distances: [Double] = []
        if let ear = leftEar, let shoulder = leftShoulder,
           ear.confidence >= minConfidence, shoulder.confidence >= minConfidence {
            distances.append(abs(ear.y - shoulder.y))
        }
        if let ear = rightEar, let shoulder = rightShoulder,
           ear.confidence >= minConfidence, shoulder.confidence >= minConfidence {
            distances.append(abs(ear.y - shoulder.y))
        }
        guard !distances.isEmpty else { return nil }
        return distances.reduce(0, +) / Double(distances.count)
    }

    private func midpoint(_ a: PosePoint2D?, _ b: PosePoint2D?, minConfidence: Double) -> (x: Double, y: Double)? {
        switch (a, b) {
        case (let p1?, let p2?) where p1.confidence >= minConfidence && p2.confidence >= minConfidence:
            return ((p1.x + p2.x) * 0.5, (p1.y + p2.y) * 0.5)
        case (let p1?, _) where p1.confidence >= minConfidence:
            return (p1.x, p1.y)
        case (_, let p2?) where p2.confidence >= minConfidence:
            return (p2.x, p2.y)
        default:
            return nil
        }
    }
}

/// 可选同侧腕表相对姿态摘要（缺测时自动关闭依赖腕表的纠错规则）。
public struct WristMotionSample: Sendable, Codable, Equatable {
    public let side: WorkingSide
    /// 相对中立姿态的屈腕/背伸角度（度，正值表示屈腕/背伸偏离）。
    public let flexionDegrees: Double?
    /// 相对中立姿态的绕前臂轴旋内/旋外变化量（度，正值表示外旋/旋后，负值表示内旋倒水）。
    public let twistDegrees: Double?
    /// 可选实测向心速度（米/秒，仅经尺度标定后提供）。
    public let concentricVelocityMPS: Double?

    public init(
        side: WorkingSide,
        flexionDegrees: Double? = nil,
        twistDegrees: Double? = nil,
        concentricVelocityMPS: Double? = nil
    ) {
        self.side = side
        self.flexionDegrees = flexionDegrees
        self.twistDegrees = twistDegrees
        self.concentricVelocityMPS = concentricVelocityMPS
    }
}

/// 2D 上肢训练单帧输入（包含单人校验、左右臂、可选躯干与可选同侧腕部摘要）。
public struct UpperBodyPoseFrame2D: Sendable, Codable, Equatable {
    public let timestampMs: Int64
    public let personCount: Int
    public let leftArm: ArmLandmarks2D?
    public let rightArm: ArmLandmarks2D?
    public let torso: TorsoLandmarks2D?
    public let wrist: WristMotionSample?
    /// 可选实验特征：卧推肘外展角（仅在无遮挡且显式提供时参与判断）。
    public let benchElbowFlareDegrees: Double?

    public init(
        timestampMs: Int64,
        personCount: Int,
        leftArm: ArmLandmarks2D? = nil,
        rightArm: ArmLandmarks2D? = nil,
        torso: TorsoLandmarks2D? = nil,
        wrist: WristMotionSample? = nil,
        benchElbowFlareDegrees: Double? = nil
    ) {
        self.timestampMs = timestampMs
        self.personCount = personCount
        self.leftArm = leftArm
        self.rightArm = rightArm
        self.torso = torso
        self.wrist = wrist
        self.benchElbowFlareDegrees = benchElbowFlareDegrees
    }
}

/// 4 大哑铃动作可热调初版阈值配置（对齐 `docs/specs/exercise-rules-v1.md`）。
public struct ExerciseRuleConfig: Sendable, Codable, Equatable {
    public let minConfidence: Double
    public let maxFrameGapMs: Int64
    public let minConcentricMs: Int64
    public let minRepDurationMs: Int64
    public let maxRepDurationMs: Int64
    public let cueCooldownMs: Int64

    // 划船阈值
    public let rowStartElbowRelativeY: Double
    public let rowPeakElbowRelativeY: Double
    public let rowTorsoTwistMaxDegrees: Double
    public let rowShortRomRatio: Double
    public let rowMinEccentricMs: Int64
    public let rowWristFlexionMaxDegrees: Double

    // 侧平举阈值
    public let latRestAngleDegrees: Double
    public let latPeakAngleDegrees: Double
    public let latReturnAngleDegrees: Double
    public let latAttemptThresholdDegrees: Double
    public let latWristTwistMaxDegrees: Double
    public let latAsymmetryTorsoRatio: Double
    public let latTorsoTiltMaxDegrees: Double
    public let latShrugDropRatio: Double

    // 卧推阈值
    public let benchTopElbowAngleDegrees: Double
    public let benchBottomElbowAngleDegrees: Double
    public let benchWristExtensionMaxDegrees: Double
    public let benchAsymmetryRatio: Double
    public let benchShortRomRatio: Double
    public let benchElbowFlareMaxDegrees: Double

    // 弯举阈值
    public let curlExtendedAngleDegrees: Double
    public let curlFlexedAngleDegrees: Double
    public let curlReturnAngleDegrees: Double
    public let curlMinArcDegrees: Double
    public let curlElbowDriftMaxDegrees: Double
    public let curlTorsoSwingMaxDegrees: Double
    public let curlMinSupinationDegrees: Double
    public let curlMinEccentricMs: Int64

    public init(
        minConfidence: Double = 0.45,
        maxFrameGapMs: Int64 = 600,
        minConcentricMs: Int64 = 300,
        minRepDurationMs: Int64 = 800,
        maxRepDurationMs: Int64 = 8_000,
        cueCooldownMs: Int64 = 2_500,
        rowStartElbowRelativeY: Double = -0.10,
        rowPeakElbowRelativeY: Double = 0.02,
        rowTorsoTwistMaxDegrees: Double = 18.0,
        rowShortRomRatio: Double = 0.80,
        rowMinEccentricMs: Int64 = 800,
        rowWristFlexionMaxDegrees: Double = 18.0,
        latRestAngleDegrees: Double = 20.0,
        latPeakAngleDegrees: Double = 75.0,
        latReturnAngleDegrees: Double = 25.0,
        latAttemptThresholdDegrees: Double = 45.0,
        latWristTwistMaxDegrees: Double = 20.0,
        latAsymmetryTorsoRatio: Double = 0.08,
        latTorsoTiltMaxDegrees: Double = 12.0,
        latShrugDropRatio: Double = 0.20,
        benchTopElbowAngleDegrees: Double = 150.0,
        benchBottomElbowAngleDegrees: Double = 100.0,
        benchWristExtensionMaxDegrees: Double = 18.0,
        benchAsymmetryRatio: Double = 0.10,
        benchShortRomRatio: Double = 0.80,
        benchElbowFlareMaxDegrees: Double = 75.0,
        curlExtendedAngleDegrees: Double = 145.0,
        curlFlexedAngleDegrees: Double = 55.0,
        curlReturnAngleDegrees: Double = 140.0,
        curlMinArcDegrees: Double = 95.0,
        curlElbowDriftMaxDegrees: Double = 20.0,
        curlTorsoSwingMaxDegrees: Double = 12.0,
        curlMinSupinationDegrees: Double = 20.0,
        curlMinEccentricMs: Int64 = 800
    ) {
        self.minConfidence = minConfidence
        self.maxFrameGapMs = maxFrameGapMs
        self.minConcentricMs = minConcentricMs
        self.minRepDurationMs = minRepDurationMs
        self.maxRepDurationMs = maxRepDurationMs
        self.cueCooldownMs = cueCooldownMs
        self.rowStartElbowRelativeY = rowStartElbowRelativeY
        self.rowPeakElbowRelativeY = rowPeakElbowRelativeY
        self.rowTorsoTwistMaxDegrees = rowTorsoTwistMaxDegrees
        self.rowShortRomRatio = rowShortRomRatio
        self.rowMinEccentricMs = rowMinEccentricMs
        self.rowWristFlexionMaxDegrees = rowWristFlexionMaxDegrees
        self.latRestAngleDegrees = latRestAngleDegrees
        self.latPeakAngleDegrees = latPeakAngleDegrees
        self.latReturnAngleDegrees = latReturnAngleDegrees
        self.latAttemptThresholdDegrees = latAttemptThresholdDegrees
        self.latWristTwistMaxDegrees = latWristTwistMaxDegrees
        self.latAsymmetryTorsoRatio = latAsymmetryTorsoRatio
        self.latTorsoTiltMaxDegrees = latTorsoTiltMaxDegrees
        self.latShrugDropRatio = latShrugDropRatio
        self.benchTopElbowAngleDegrees = benchTopElbowAngleDegrees
        self.benchBottomElbowAngleDegrees = benchBottomElbowAngleDegrees
        self.benchWristExtensionMaxDegrees = benchWristExtensionMaxDegrees
        self.benchAsymmetryRatio = benchAsymmetryRatio
        self.benchShortRomRatio = benchShortRomRatio
        self.benchElbowFlareMaxDegrees = benchElbowFlareMaxDegrees
        self.curlExtendedAngleDegrees = curlExtendedAngleDegrees
        self.curlFlexedAngleDegrees = curlFlexedAngleDegrees
        self.curlReturnAngleDegrees = curlReturnAngleDegrees
        self.curlMinArcDegrees = curlMinArcDegrees
        self.curlElbowDriftMaxDegrees = curlElbowDriftMaxDegrees
        self.curlTorsoSwingMaxDegrees = curlTorsoSwingMaxDegrees
        self.curlMinSupinationDegrees = curlMinSupinationDegrees
        self.curlMinEccentricMs = curlMinEccentricMs
    }
}

/// 单次可评价复盘记录（仅在完整观测并完成一次后生成）。
public struct RepEvaluationSummary: Sendable, Codable, Equatable {
    public let repIndex: Int
    public let startMs: Int64
    public let peakMs: Int64
    public let endMs: Int64
    public let concentricMs: Int64
    public let eccentricMs: Int64
    public let triggeredCues: [CoachingCueID]
    public let concentricVelocityMPS: Double?

    public var isClean: Bool { triggeredCues.isEmpty }

    public init(
        repIndex: Int,
        startMs: Int64,
        peakMs: Int64,
        endMs: Int64,
        concentricMs: Int64,
        eccentricMs: Int64,
        triggeredCues: [CoachingCueID],
        concentricVelocityMPS: Double? = nil
    ) {
        self.repIndex = repIndex
        self.startMs = startMs
        self.peakMs = peakMs
        self.endMs = endMs
        self.concentricMs = concentricMs
        self.eccentricMs = eccentricMs
        self.triggeredCues = triggeredCues
        self.concentricVelocityMPS = concentricVelocityMPS
    }
}

/// 哑铃姿态引擎单帧输出：包含计数/暂停/待核对状态，以及本次帧触发的至多一条端侧提示。
public struct DumbbellEngineUpdate: Sendable, Equatable {
    public let state: RepEngineUpdate
    public let cue: CoachingCue?

    public init(state: RepEngineUpdate, cue: CoachingCue? = nil) {
        self.state = state
        self.cue = cue
    }
}

/// 首批 4 大哑铃动作（划船、侧平举、卧推、弯举）统一确定性计次与纠偏引擎。
public struct DumbbellRepEngine: Sendable {
    public enum Kind: String, CaseIterable, Codable, Sendable, Equatable {
        case singleArmRow = "single_arm_dumbbell_row"
        case lateralRaise = "dumbbell_lateral_raise"
        case benchPress = "dumbbell_bench_press"
        case bicepCurl = "dumbbell_bicep_curl"

        public var defaultSide: WorkingSide {
            switch self {
            case .singleArmRow, .bicepCurl: return .right
            case .lateralRaise, .benchPress: return .bilateral
            }
        }
    }

    private enum CyclePhase: Sendable {
        case calibrating
        case ready
        case outward(startMs: Int64, extremeValue: Double, extremeMs: Int64)
        case returning(startMs: Int64, peakMs: Int64, peakValue: Double)
    }

    public let kind: Kind
    public let workingSide: WorkingSide
    public let config: ExerciseRuleConfig
    public private(set) var completedReps: Int = 0
    public private(set) var repSummaries: [RepEvaluationSummary] = []

    private var phase: CyclePhase = .calibrating
    private var lastTimestampMs: Int64?
    private var groupingWindow = GroupingWindow()
    private var cuePolicy: CoachingCuePolicy

    // 首标校准基线与本周期观测缓存
    private var baselineRom: Double?
    private var baselineShoulderEarDist: Double?
    private var cycleCues: [CoachingCueID] = []
    private var cycleStartValue: Double = 0
    private var cycleConcentricVelocity: Double?

    public init(
        kind: Kind,
        workingSide: WorkingSide? = nil,
        config: ExerciseRuleConfig = ExerciseRuleConfig()
    ) {
        self.kind = kind
        self.workingSide = workingSide ?? kind.defaultSide
        self.config = config
        self.cuePolicy = CoachingCuePolicy(cooldownMs: config.cueCooldownMs)
    }

    public mutating func reset() {
        completedReps = 0
        repSummaries.removeAll()
        phase = .calibrating
        lastTimestampMs = nil
        groupingWindow.reset()
        cuePolicy.reset()
        baselineRom = nil
        baselineShoulderEarDist = nil
        cycleCues.removeAll()
        cycleConcentricVelocity = nil
    }

    public mutating func setUserReportedDiscomfort(_ discomfort: Bool) {
        cuePolicy.setUserReportedDiscomfort(discomfort)
    }

    public mutating func resumeAfterReview() {
        phase = .calibrating
        lastTimestampMs = nil
        groupingWindow.reset()
        cycleCues.removeAll()
        cuePolicy.notifyPhaseChanged()
    }

    public mutating func interrupt() {
        phase = .calibrating
        lastTimestampMs = nil
        groupingWindow.reset()
        cycleCues.removeAll()
        cuePolicy.notifyPhaseChanged()
    }

    /// 当前组内速度下降 VL%（仅在至少 2 次有效向心速度时返回）。
    public var currentVelocityLossPercent: Double? {
        VelocityLossCalculator.velocityLossPercent(
            concentricVelocitiesMetersPerSecond: repSummaries.compactMap(\.concentricVelocityMPS)
        )
    }

    public mutating func process(_ frame: UpperBodyPoseFrame2D) -> DumbbellEngineUpdate {
        let ts = frame.timestampMs
        if let prev = lastTimestampMs {
            if ts < prev {
                return pause(reason: "clockJump", at: ts)
            }
            if ts - prev > config.maxFrameGapMs {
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

        // 选择工作侧主臂（缺必需点立即暂停丢弃半次）
        guard let primaryArm = selectPrimaryArm(from: frame),
              primaryArm.minimumConfidence >= config.minConfidence else {
            return pause(reason: "lowConfidence", at: ts)
        }

        lastTimestampMs = ts

        if let v = matchingWristSample(from: frame)?.concentricVelocityMPS, v.isFinite, v > 0 {
            cycleConcentricVelocity = max(cycleConcentricVelocity ?? 0, v)
        }

        switch kind {
        case .singleArmRow:
            return processSingleArmRow(frame: frame, arm: primaryArm, at: ts)
        case .lateralRaise:
            return processLateralRaise(frame: frame, primaryArm: primaryArm, at: ts)
        case .benchPress:
            return processBenchPress(frame: frame, primaryArm: primaryArm, at: ts)
        case .bicepCurl:
            return processBicepCurl(frame: frame, arm: primaryArm, at: ts)
        }
    }

    // MARK: - #1 单臂哑铃划船

    private mutating func processSingleArmRow(
        frame: UpperBodyPoseFrame2D,
        arm: ArmLandmarks2D,
        at ts: Int64
    ) -> DumbbellEngineUpdate {
        // 相对躯干/肩部高度：肘高于起始下垂位置越多数值越大
        let metric = arm.elbow.y - arm.shoulder.y
        var cue: CoachingCue?

        // 实时躯干扭转与屈腕检查（缺证据自动关闭）
        if let twist = frame.torso?.shoulderHipTwistDegrees(minConfidence: config.minConfidence),
           twist > config.rowTorsoTwistMaxDegrees {
            cue = emitCue(.rowTorsoTwist, evidence: "torso_twist=\(Int(twist))deg", at: ts)
        } else if let flexion = matchingWristSample(from: frame)?.flexionDegrees,
                  abs(flexion) > config.rowWristFlexionMaxDegrees {
            cue = emitCue(.rowWristCurl, evidence: "wrist_flexion=\(Int(abs(flexion)))deg", at: ts)
        }

        switch phase {
        case .calibrating:
            if metric <= config.rowStartElbowRelativeY {
                phase = .ready
                cycleStartValue = metric
                return DumbbellEngineUpdate(state: .counting(completedReps), cue: cue)
            }
            return DumbbellEngineUpdate(state: .calibrating, cue: cue)

        case .ready:
            if metric > config.rowStartElbowRelativeY + 0.03 {
                phase = .outward(startMs: ts, extremeValue: metric, extremeMs: ts)
                cycleStartValue = min(cycleStartValue, config.rowStartElbowRelativeY)
                cycleCues.removeAll()
                cycleConcentricVelocity = nil
                _ = groupingWindow.update(.moving, at: ts)
                return DumbbellEngineUpdate(state: .counting(completedReps), cue: cue)
            }
            if completedReps > 0 && groupingWindow.update(.still, at: ts) {
                return DumbbellEngineUpdate(state: .suggestReview(completed: completedReps), cue: nil)
            }
            return DumbbellEngineUpdate(state: .counting(completedReps), cue: cue)

        case .outward(let startMs, let maxVal, let maxMs):
            _ = groupingWindow.update(.moving, at: ts)
            let updatedMax = max(maxVal, metric)
            let updatedMaxMs = metric >= maxVal ? ts : maxMs
            if updatedMax >= config.rowPeakElbowRelativeY && metric < updatedMax - 0.02 {
                phase = .returning(startMs: startMs, peakMs: updatedMaxMs, peakValue: updatedMax)
            } else if metric <= config.rowStartElbowRelativeY {
                // 未达顶位即提前回落：如幅度显著但低于 80% 首标，提示行程不足
                let rom = max(0, updatedMax - cycleStartValue)
                if let base = baselineRom, rom > 0.04, rom < base * config.rowShortRomRatio {
                    cue = cue ?? emitCue(.rowShortRom, evidence: "rom_ratio=\(Int(rom / base * 100))%", at: ts)
                }
                phase = .ready
            } else {
                phase = .outward(startMs: startMs, extremeValue: updatedMax, extremeMs: updatedMaxMs)
            }
            return DumbbellEngineUpdate(state: .counting(completedReps), cue: cue)

        case .returning(let startMs, let peakMs, let peakValue):
            if metric <= config.rowStartElbowRelativeY {
                let rom = max(0, peakValue - cycleStartValue)
                if let base = baselineRom {
                    if rom < base * config.rowShortRomRatio {
                        cue = cue ?? emitCue(.rowShortRom, evidence: "rom_ratio=\(Int(rom / base * 100))%", at: ts)
                    }
                } else if rom > 0 {
                    baselineRom = rom
                }
                let eccentricMs = ts - peakMs
                if eccentricMs < config.rowMinEccentricMs {
                    cue = cue ?? emitCue(.rowFastEcc, evidence: "eccentric_ms=\(eccentricMs)", at: ts)
                }
                completeRep(startMs: startMs, peakMs: peakMs, endMs: ts)
                return DumbbellEngineUpdate(state: .counting(completedReps), cue: cue)
            }
            _ = groupingWindow.update(.moving, at: ts)
            return DumbbellEngineUpdate(state: .counting(completedReps), cue: cue)
        }
    }

    // MARK: - #2 哑铃侧平举

    private mutating func processLateralRaise(
        frame: UpperBodyPoseFrame2D,
        primaryArm: ArmLandmarks2D,
        at ts: Int64
    ) -> DumbbellEngineUpdate {
        guard let angle = primaryArm.shoulderToWristElevationDegrees() else {
            return pause(reason: "lowConfidence", at: ts)
        }
        var cue: CoachingCue?

        // 实时检查：腕内旋（倒水式）、双侧高度差（双臂均可见才判）、耸肩/躯干倾斜
        if let twist = matchingWristSample(from: frame)?.twistDegrees,
           twist < -config.latWristTwistMaxDegrees {
            cue = emitCue(.latWristTwist, evidence: "wrist_internal_twist=\(Int(abs(twist)))deg", at: ts)
        } else if let left = frame.leftArm, let right = frame.rightArm,
                  left.minimumConfidence >= config.minConfidence,
                  right.minimumConfidence >= config.minConfidence,
                  let torsoLen = frame.torso?.torsoLength(minConfidence: config.minConfidence) {
            let diffRatio = abs(left.wrist.y - right.wrist.y) / torsoLen
            if diffRatio > config.latAsymmetryTorsoRatio {
                cue = emitCue(.latAsym, evidence: "wrist_diff_ratio=\(Int(diffRatio * 100))%", at: ts)
            }
        }

        if cue == nil {
            if let tilt = frame.torso?.torsoTiltDegrees(minConfidence: config.minConfidence),
               tilt > config.latTorsoTiltMaxDegrees {
                cue = emitCue(.latShrug, evidence: "torso_tilt=\(Int(tilt))deg", at: ts)
            } else if let earDist = frame.torso?.shoulderEarVerticalDistance(minConfidence: config.minConfidence) {
                if let base = baselineShoulderEarDist, base > 1e-4 {
                    if earDist < base * (1.0 - config.latShrugDropRatio) {
                        cue = emitCue(.latShrug, evidence: "shoulder_ear_drop", at: ts)
                    }
                } else if angle <= config.latRestAngleDegrees {
                    baselineShoulderEarDist = earDist
                }
            }
        }

        switch phase {
        case .calibrating:
            if angle <= config.latRestAngleDegrees {
                phase = .ready
                return DumbbellEngineUpdate(state: .counting(completedReps), cue: cue)
            }
            return DumbbellEngineUpdate(state: .calibrating, cue: cue)

        case .ready:
            if angle > config.latRestAngleDegrees + 5.0 {
                phase = .outward(startMs: ts, extremeValue: angle, extremeMs: ts)
                cycleCues.removeAll()
                cycleConcentricVelocity = nil
                _ = groupingWindow.update(.moving, at: ts)
                return DumbbellEngineUpdate(state: .counting(completedReps), cue: cue)
            }
            if completedReps > 0 && groupingWindow.update(.still, at: ts) {
                return DumbbellEngineUpdate(state: .suggestReview(completed: completedReps), cue: nil)
            }
            return DumbbellEngineUpdate(state: .counting(completedReps), cue: cue)

        case .outward(let startMs, let maxAngle, let maxMs):
            _ = groupingWindow.update(.moving, at: ts)
            let updatedMax = max(maxAngle, angle)
            let updatedMaxMs = angle >= maxAngle ? ts : maxMs
            if updatedMax >= config.latPeakAngleDegrees && angle < updatedMax - 5.0 {
                phase = .returning(startMs: startMs, peakMs: updatedMaxMs, peakValue: updatedMax)
            } else if angle <= config.latReturnAngleDegrees {
                // 明显抬起但未达 75° 即回落：提示抬高不足，不计次
                if updatedMax >= config.latAttemptThresholdDegrees && updatedMax < config.latPeakAngleDegrees {
                    cue = cue ?? emitCue(.latLowHeight, evidence: "peak_angle=\(Int(updatedMax))deg", at: ts)
                }
                phase = .ready
            } else {
                phase = .outward(startMs: startMs, extremeValue: updatedMax, extremeMs: updatedMaxMs)
            }
            return DumbbellEngineUpdate(state: .counting(completedReps), cue: cue)

        case .returning(let startMs, let peakMs, _):
            if angle <= config.latReturnAngleDegrees {
                completeRep(startMs: startMs, peakMs: peakMs, endMs: ts)
                return DumbbellEngineUpdate(state: .counting(completedReps), cue: cue)
            }
            _ = groupingWindow.update(.moving, at: ts)
            return DumbbellEngineUpdate(state: .counting(completedReps), cue: cue)
        }
    }

    // MARK: - #3 哑铃卧推（上方起点 -> 下放底位 -> 推回顶位）

    private mutating func processBenchPress(
        frame: UpperBodyPoseFrame2D,
        primaryArm: ArmLandmarks2D,
        at ts: Int64
    ) -> DumbbellEngineUpdate {
        guard let elbowAngle = primaryArm.elbowAngleDegrees() else {
            return pause(reason: "lowConfidence", at: ts)
        }
        var cue: CoachingCue?

        // 实时检查：塌腕（需腕部样本）、双侧同步（需双臂均可见）、实验肘外展（需显式无遮挡角度）
        if let wristExt = matchingWristSample(from: frame)?.flexionDegrees,
           abs(wristExt) > config.benchWristExtensionMaxDegrees {
            cue = emitCue(.benchWristExt, evidence: "wrist_ext=\(Int(abs(wristExt)))deg", at: ts)
        } else if let left = frame.leftArm, let right = frame.rightArm,
                  left.minimumConfidence >= config.minConfidence,
                  right.minimumConfidence >= config.minConfidence,
                  let torsoLen = frame.torso?.torsoLength(minConfidence: config.minConfidence) {
            let diffRatio = abs(left.wrist.y - right.wrist.y) / torsoLen
            if diffRatio > config.benchAsymmetryRatio {
                cue = emitCue(.benchAsym, evidence: "bench_asym=\(Int(diffRatio * 100))%", at: ts)
            }
        } else if let flare = frame.benchElbowFlareDegrees,
                  flare > config.benchElbowFlareMaxDegrees {
            cue = emitCue(.benchElbowFlare, evidence: "elbow_flare=\(Int(flare))deg", at: ts)
        }

        switch phase {
        case .calibrating:
            if elbowAngle >= config.benchTopElbowAngleDegrees {
                phase = .ready
                cycleStartValue = elbowAngle
                return DumbbellEngineUpdate(state: .counting(completedReps), cue: cue)
            }
            return DumbbellEngineUpdate(state: .calibrating, cue: cue)

        case .ready:
            if elbowAngle < config.benchTopElbowAngleDegrees - 8.0 {
                phase = .outward(startMs: ts, extremeValue: elbowAngle, extremeMs: ts)
                cycleStartValue = max(cycleStartValue, config.benchTopElbowAngleDegrees)
                cycleCues.removeAll()
                cycleConcentricVelocity = nil
                _ = groupingWindow.update(.moving, at: ts)
                return DumbbellEngineUpdate(state: .counting(completedReps), cue: cue)
            }
            if completedReps > 0 && groupingWindow.update(.still, at: ts) {
                return DumbbellEngineUpdate(state: .suggestReview(completed: completedReps), cue: nil)
            }
            return DumbbellEngineUpdate(state: .counting(completedReps), cue: cue)

        case .outward(let startMs, let minAngle, let minMs):
            _ = groupingWindow.update(.moving, at: ts)
            let updatedMin = min(minAngle, elbowAngle)
            let updatedMinMs = elbowAngle <= minAngle ? ts : minMs
            if updatedMin <= config.benchBottomElbowAngleDegrees && elbowAngle > updatedMin + 8.0 {
                phase = .returning(startMs: startMs, peakMs: updatedMinMs, peakValue: updatedMin)
            } else if elbowAngle >= config.benchTopElbowAngleDegrees {
                let rom = max(0, cycleStartValue - updatedMin)
                if let base = baselineRom, rom > 15.0, rom < base * config.benchShortRomRatio {
                    cue = cue ?? emitCue(.benchShortRom, evidence: "rom_ratio=\(Int(rom / base * 100))%", at: ts)
                }
                phase = .ready
            } else {
                phase = .outward(startMs: startMs, extremeValue: updatedMin, extremeMs: updatedMinMs)
            }
            return DumbbellEngineUpdate(state: .counting(completedReps), cue: cue)

        case .returning(let startMs, let bottomMs, let bottomAngle):
            if elbowAngle >= config.benchTopElbowAngleDegrees {
                let rom = max(0, elbowAngle - bottomAngle)
                if let base = baselineRom {
                    if rom < base * config.benchShortRomRatio {
                        cue = cue ?? emitCue(.benchShortRom, evidence: "rom_ratio=\(Int(rom / base * 100))%", at: ts)
                    }
                } else if rom > 0 {
                    baselineRom = rom
                }
                // 卧推下放为离心，推起为向心
                let concentricMs = ts - bottomMs
                let eccentricMs = bottomMs - startMs
                completeRep(startMs: startMs, peakMs: bottomMs, endMs: ts, concentricOverrideMs: concentricMs, eccentricOverrideMs: eccentricMs)
                return DumbbellEngineUpdate(state: .counting(completedReps), cue: cue)
            }
            _ = groupingWindow.update(.moving, at: ts)
            return DumbbellEngineUpdate(state: .counting(completedReps), cue: cue)
        }
    }

    // MARK: - #4 哑铃弯举

    private mutating func processBicepCurl(
        frame: UpperBodyPoseFrame2D,
        arm: ArmLandmarks2D,
        at ts: Int64
    ) -> DumbbellEngineUpdate {
        guard let elbowAngle = arm.elbowAngleDegrees() else {
            return pause(reason: "lowConfidence", at: ts)
        }
        var cue: CoachingCue?

        // 实时检查：大臂前移、躯干后仰摆动
        if let drift = arm.upperArmElevationDegrees(),
           drift > config.curlElbowDriftMaxDegrees {
            cue = emitCue(.curlElbowDrift, evidence: "elbow_drift=\(Int(drift))deg", at: ts)
        } else if let swing = frame.torso?.torsoTiltDegrees(minConfidence: config.minConfidence),
                  swing > config.curlTorsoSwingMaxDegrees {
            cue = emitCue(.curlTorsoSwing, evidence: "torso_swing=\(Int(swing))deg", at: ts)
        }

        switch phase {
        case .calibrating:
            if elbowAngle >= config.curlExtendedAngleDegrees {
                phase = .ready
                cycleStartValue = elbowAngle
                return DumbbellEngineUpdate(state: .counting(completedReps), cue: cue)
            }
            return DumbbellEngineUpdate(state: .calibrating, cue: cue)

        case .ready:
            if elbowAngle < config.curlExtendedAngleDegrees - 8.0 {
                phase = .outward(startMs: ts, extremeValue: elbowAngle, extremeMs: ts)
                cycleStartValue = max(cycleStartValue, elbowAngle)
                cycleCues.removeAll()
                cycleConcentricVelocity = nil
                _ = groupingWindow.update(.moving, at: ts)
                return DumbbellEngineUpdate(state: .counting(completedReps), cue: cue)
            }
            if completedReps > 0 && groupingWindow.update(.still, at: ts) {
                return DumbbellEngineUpdate(state: .suggestReview(completed: completedReps), cue: nil)
            }
            return DumbbellEngineUpdate(state: .counting(completedReps), cue: cue)

        case .outward(let startMs, let minAngle, let minMs):
            _ = groupingWindow.update(.moving, at: ts)
            let updatedMin = min(minAngle, elbowAngle)
            let updatedMinMs = elbowAngle <= minAngle ? ts : minMs
            let arc = cycleStartValue - updatedMin
            if (updatedMin <= config.curlFlexedAngleDegrees || arc >= config.curlMinArcDegrees)
                && elbowAngle > updatedMin + 6.0 {
                // 顶峰旋后检查（仅在同侧腕表提供旋后角度时触发）
                if let supination = matchingWristSample(from: frame)?.twistDegrees,
                   supination < config.curlMinSupinationDegrees {
                    cue = cue ?? emitCue(.curlWristSup, evidence: "supination=\(Int(supination))deg", at: ts)
                }
                phase = .returning(startMs: startMs, peakMs: updatedMinMs, peakValue: updatedMin)
            } else if elbowAngle >= config.curlReturnAngleDegrees {
                phase = .ready
            } else {
                phase = .outward(startMs: startMs, extremeValue: updatedMin, extremeMs: updatedMinMs)
            }
            return DumbbellEngineUpdate(state: .counting(completedReps), cue: cue)

        case .returning(let startMs, let peakMs, _):
            if elbowAngle >= config.curlReturnAngleDegrees {
                let eccentricMs = ts - peakMs
                if eccentricMs < config.curlMinEccentricMs {
                    cue = cue ?? emitCue(.curlFastEcc, evidence: "eccentric_ms=\(eccentricMs)", at: ts)
                }
                completeRep(startMs: startMs, peakMs: peakMs, endMs: ts)
                return DumbbellEngineUpdate(state: .counting(completedReps), cue: cue)
            }
            _ = groupingWindow.update(.moving, at: ts)
            return DumbbellEngineUpdate(state: .counting(completedReps), cue: cue)
        }
    }

    // MARK: - Helpers

    private mutating func completeRep(
        startMs: Int64,
        peakMs: Int64,
        endMs: Int64,
        concentricOverrideMs: Int64? = nil,
        eccentricOverrideMs: Int64? = nil
    ) {
        phase = .ready
        cuePolicy.notifyPhaseChanged()
        let totalMs = endMs - startMs
        let concentricMs = concentricOverrideMs ?? (peakMs - startMs)
        let eccentricMs = eccentricOverrideMs ?? (endMs - peakMs)

        if concentricMs >= config.minConcentricMs
            && totalMs >= config.minRepDurationMs
            && totalMs <= config.maxRepDurationMs {
            completedReps += 1
            repSummaries.append(RepEvaluationSummary(
                repIndex: completedReps,
                startMs: startMs,
                peakMs: peakMs,
                endMs: endMs,
                concentricMs: concentricMs,
                eccentricMs: eccentricMs,
                triggeredCues: cycleCues,
                concentricVelocityMPS: cycleConcentricVelocity
            ))
            _ = groupingWindow.update(.completedRep, at: endMs)
        } else {
            _ = groupingWindow.update(.moving, at: endMs)
        }
        cycleCues.removeAll()
        cycleConcentricVelocity = nil
    }

    private mutating func emitCue(_ id: CoachingCueID, evidence: String, at ts: Int64) -> CoachingCue? {
        if !cycleCues.contains(id) {
            cycleCues.append(id)
        }
        let candidate = CoachingCue(
            cueID: id,
            side: workingSide.rawValue,
            repIndex: completedReps + 1,
            evidence: evidence,
            issuedAtMs: ts,
            validityMs: config.cueCooldownMs
        )
        return cuePolicy.admit(candidate)
    }

    private mutating func pause(reason: String, at ts: Int64) -> DumbbellEngineUpdate {
        phase = .calibrating
        cycleCues.removeAll()
        if ts >= (lastTimestampMs ?? 0) {
            lastTimestampMs = ts
        }
        _ = groupingWindow.update(.signalLost, at: ts)
        cuePolicy.notifyPhaseChanged()
        return DumbbellEngineUpdate(state: .paused(completed: completedReps, reason: reason), cue: nil)
    }

    private func selectPrimaryArm(from frame: UpperBodyPoseFrame2D) -> ArmLandmarks2D? {
        switch workingSide {
        case .left:
            return frame.leftArm
        case .right:
            return frame.rightArm
        case .bilateral:
            switch (frame.leftArm, frame.rightArm) {
            case (let left?, let right?):
                return left.minimumConfidence >= right.minimumConfidence ? left : right
            case (let left?, nil):
                return left
            case (nil, let right?):
                return right
            case (nil, nil):
                return nil
            }
        }
    }

    /// 严格校验腕表佩戴侧与工作侧一致；另一侧腕表绝不参与单臂评价。
    private func matchingWristSample(from frame: UpperBodyPoseFrame2D) -> WristMotionSample? {
        guard let wrist = frame.wrist else { return nil }
        if workingSide == .bilateral {
            return wrist
        }
        return wrist.side == workingSide ? wrist : nil
    }
}
