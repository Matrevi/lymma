/// 每组独立识别。保留首个完整周期的状态机，避免先识别再重新起算。
public struct AutomaticRepEngine: Sendable {
    private var squat = SquatRepEngine()
    private var arms: [DumbbellRepEngine] = DumbbellRepEngine.Kind.allCases.flatMap { kind -> [DumbbellRepEngine] in
        [WorkingSide.left, .right].map { DumbbellRepEngine(kind: kind, workingSide: $0) }
    }
    private var selectedArm: Int?
    private var discomfort = false

    public init() {}

    public var exerciseID: String? {
        if let selectedArm { return arms[selectedArm].kind.rawValue }
        return squat.completedReps > 0 ? ExerciseCatalog.bodyweightSquatID : nil
    }

    public var completedReps: Int {
        selectedArm.map { arms[$0].completedReps } ?? squat.completedReps
    }

    public var repSummaries: [RepEvaluationSummary] {
        selectedArm.map { arms[$0].repSummaries } ?? squat.repSummaries
    }

    public mutating func setUserReportedDiscomfort(_ value: Bool) {
        discomfort = value
        squat.setUserReportedDiscomfort(value)
        for index in arms.indices { arms[index].setUserReportedDiscomfort(value) }
    }

    public mutating func interrupt() {
        squat.interrupt()
        for index in arms.indices { arms[index].interrupt() }
    }

    public mutating func resumeAfterReview() {
        if let selectedArm { arms[selectedArm].resumeAfterReview() }
        else { squat.resumeAfterReview() }
    }

    public mutating func process(legs: PoseFrame2D, upper: UpperBodyPoseFrame2D) -> DumbbellEngineUpdate {
        guard legs.timestampMs == upper.timestampMs, legs.timestampMs >= 0,
              legs.personCount == upper.personCount, legs.personCount == 1 else {
            interrupt()
            let reason = legs.personCount > 1 || upper.personCount > 1 ? "multiplePeople"
                : legs.personCount == 0 || upper.personCount == 0 ? "noPerson" : "trackingLost"
            return .init(state: .paused(completed: completedReps, reason: reason))
        }

        if let selectedArm {
            guard Self.matches(arms[selectedArm], upper) else {
                arms[selectedArm].interrupt()
                return .init(state: .paused(completed: completedReps, reason: "lowConfidence"))
            }
            return arms[selectedArm].process(upper)
        }

        let knownSquat = squat.completedReps > 0
        let lower = squat.process(legs)
        if knownSquat { return .init(state: lower, cue: squat.latestCue) }

        var winner: Int?
        var hasArm = false
        for index in arms.indices {
            guard Self.matches(arms[index], upper) else {
                arms[index].interrupt()
                continue
            }
            hasArm = true
            _ = arms[index].process(upper)
            guard arms[index].completedReps > 0 else { continue }
            // 双臂同时完成同一动作只计一次。多种动作同时成立则重新观察。
            if squat.completedReps > 0 || (winner.map { arms[$0].kind != arms[index].kind } ?? false) {
                let muted = discomfort
                self = Self()
                setUserReportedDiscomfort(muted)
                return .init(state: .calibrating)
            }
            winner = winner ?? index
        }
        selectedArm = winner
        if completedReps > 0 { return .init(state: .counting(completedReps)) }
        if !hasArm, case .paused = lower { return .init(state: lower) }
        return .init(state: .calibrating)
    }

    /// 先限定躯干朝向和手臂方向，再让各规则验证完整回程。单独的屈肘角不足以区分卧推与弯举。
    private static func matches(_ engine: DumbbellRepEngine, _ frame: UpperBodyPoseFrame2D) -> Bool {
        let confidence = engine.config.minConfidence
        guard let arm = engine.workingSide == .left ? frame.leftArm : frame.rightArm,
              arm.minimumConfidence >= confidence,
              let tilt = frame.torso?.torsoTiltDegrees(minConfidence: confidence),
              let elevation = arm.upperArmElevationDegrees(),
              let elbow = arm.elbowAngleDegrees() else { return false }
        switch engine.kind {
        case .bicepCurl:
            return tilt <= 30 && elevation <= 45
        case .lateralRaise:
            return tilt <= 30 && elbow >= 130 && elevation <= 115
        case .benchPress:
            return (65...115).contains(tilt) && arm.wrist.y > arm.shoulder.y
        case .singleArmRow:
            return (40...115).contains(tilt) && arm.wrist.y < arm.shoulder.y && arm.wrist.y < arm.elbow.y
        }
    }
}
