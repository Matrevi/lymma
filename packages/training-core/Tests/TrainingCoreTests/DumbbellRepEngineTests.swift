import Foundation
import Testing
import TrainingCore

private func pt(_ x: Double, _ y: Double, conf: Double = 0.9) -> PosePoint2D {
    PosePoint2D(x: x, y: y, confidence: conf)
}

/// 构造指定肘角（度）与大臂前移角（度）的单侧手臂关键点。
private func armWith(
    elbowAngleDegrees: Double,
    upperArmForwardDegrees: Double = 0,
    shoulderX: Double = 0.5,
    shoulderY: Double = 0.7,
    conf: Double = 0.9
) -> ArmLandmarks2D {
    let upperLen = 0.2
    let lowerLen = 0.2
    let upperRad = upperArmForwardDegrees * .pi / 180.0
    // 0° 为竖直向下 (0, -1)，前移为 (+sin, -cos)
    let elbowX = shoulderX + upperLen * sin(upperRad)
    let elbowY = shoulderY - upperLen * cos(upperRad)

    // 向量 u = shoulder - elbow，从 u 逆时针旋转 elbowAngleDegrees 得到 wrist 方向
    let ux = shoulderX - elbowX
    let uy = shoulderY - elbowY
    let uAngle = atan2(uy, ux)
    let wristAngle = uAngle - (elbowAngleDegrees * .pi / 180.0)
    let wristX = elbowX + lowerLen * cos(wristAngle)
    let wristY = elbowY + lowerLen * sin(wristAngle)

    return ArmLandmarks2D(
        shoulder: pt(shoulderX, shoulderY, conf: conf),
        elbow: pt(elbowX, elbowY, conf: conf),
        wrist: pt(wristX, wristY, conf: conf)
    )
}

/// 构造侧平举指定抬升角（度，0° 下垂、90° 平举）的手臂关键点。
private func lateralArm(elevationDegrees: Double, sideSign: Double, shoulderX: Double, shoulderY: Double = 0.7) -> ArmLandmarks2D {
    let rad = elevationDegrees * .pi / 180.0
    let elbow = pt(shoulderX + sideSign * 0.15 * sin(rad), shoulderY - 0.15 * cos(rad))
    let wrist = pt(shoulderX + sideSign * 0.30 * sin(rad), shoulderY - 0.30 * cos(rad))
    return ArmLandmarks2D(shoulder: pt(shoulderX, shoulderY), elbow: elbow, wrist: wrist)
}

@Test func allSixteenCueIDsHaveNonEmptyChineseSpokenCopyAndRespectCooldownAndDiscomfort() {
    #expect(CoachingCueID.allCases.count == 16)
    for cue in CoachingCueID.allCases {
        #expect(!cue.spokenText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    var policy = CoachingCuePolicy(cooldownMs: 2_500)
    let first = CoachingCue(cueID: .curlElbowDrift, side: "right", repIndex: 1, evidence: "drift=25", issuedAtMs: 1_000)
    #expect(policy.admit(first) != nil)

    // 2499 ms 内同类冷却拦截
    let tooSoon = CoachingCue(cueID: .curlElbowDrift, side: "right", repIndex: 1, evidence: "drift=26", issuedAtMs: 3_499)
    #expect(policy.admit(tooSoon) == nil)

    // 达到 2500 ms 放行
    let afterCooldown = CoachingCue(cueID: .curlElbowDrift, side: "right", repIndex: 2, evidence: "drift=26", issuedAtMs: 3_500)
    #expect(policy.admit(afterCooldown) != nil)

    // 用户报告不适时立即阻断全部激励提示
    policy.setUserReportedDiscomfort(true)
    let blocked = CoachingCue(cueID: .curlTorsoSwing, side: "right", repIndex: 2, evidence: "swing=15", issuedAtMs: 10_000)
    #expect(policy.admit(blocked) == nil)
}

@Test func bicepCurlCountsRepsEmitsCuesAndRespectsMissingWristEvidence() {
    var engine = DumbbellRepEngine(kind: .bicepCurl, workingSide: .right)

    // 校准伸展位
    _ = engine.process(UpperBodyPoseFrame2D(timestampMs: 0, personCount: 1, rightArm: armWith(elbowAngleDegrees: 165)))

    // 第 1 次标准弯举（无腕表数据时不误报 curl_wrist_sup）
    let seq1: [(Int64, Double)] = [
        (200, 130), (500, 85), (800, 48), (1_100, 75), (1_500, 120), (1_900, 160)
    ]
    var triggered1: [CoachingCueID] = []
    for (t, ang) in seq1 {
        let out = engine.process(UpperBodyPoseFrame2D(
            timestampMs: t,
            personCount: 1,
            rightArm: armWith(elbowAngleDegrees: ang),
            wrist: nil
        ))
        if let c = out.cue { triggered1.append(c.cueID) }
    }
    #expect(engine.completedReps == 1)
    #expect(triggered1.isEmpty)
    #expect(engine.repSummaries.count == 1)
    #expect(engine.repSummaries[0].isClean)

    // 第 2 次：大臂前移 > 20° + 离心过快 (< 800 ms) + 同侧腕表旋后不足 (< 20°)
    var triggered2: [CoachingCueID] = []
    let seq2: [(Int64, Double, Double, WristMotionSample?)] = [
        (2_200, 130, 26, WristMotionSample(side: .right, twistDegrees: 10, concentricVelocityMPS: 0.50)),
        (2_600, 48, 5, WristMotionSample(side: .right, twistDegrees: 10, concentricVelocityMPS: 0.50)),
        (2_850, 70, 5, WristMotionSample(side: .right, twistDegrees: 10)),
        (3_100, 155, 5, nil) // eccentric = 3100 - 2600 = 500 ms < 800 ms
    ]
    for (t, ang, drift, wrist) in seq2 {
        let out = engine.process(UpperBodyPoseFrame2D(
            timestampMs: t,
            personCount: 1,
            rightArm: armWith(elbowAngleDegrees: ang, upperArmForwardDegrees: drift),
            wrist: wrist
        ))
        if let c = out.cue { triggered2.append(c.cueID) }
    }
    #expect(engine.completedReps == 2)
    #expect(triggered2.contains(.curlElbowDrift))
    #expect(engine.repSummaries[1].triggeredCues.contains(.curlFastEcc))
}

@Test func singleArmRowLateralRaiseAndBenchPressCountAndCheckCues() {
    // 1. 单臂哑铃划船 + 躯干扭转提示
    var rowEngine = DumbbellRepEngine(kind: .singleArmRow, workingSide: .right)
    func rowArm(elbowRelY: Double) -> ArmLandmarks2D {
        ArmLandmarks2D(shoulder: pt(0.5, 0.6), elbow: pt(0.5, 0.6 + elbowRelY), wrist: pt(0.5, 0.4))
    }
    _ = rowEngine.process(UpperBodyPoseFrame2D(timestampMs: 0, personCount: 1, rightArm: rowArm(elbowRelY: -0.15)))
    let rowFrames: [(Int64, Double)] = [
        (200, -0.05), (500, 0.05), (700, 0.01), (1_100, -0.06), (1_600, -0.14)
    ]
    for (t, relY) in rowFrames {
        _ = rowEngine.process(UpperBodyPoseFrame2D(timestampMs: t, personCount: 1, rightArm: rowArm(elbowRelY: relY)))
    }
    #expect(rowEngine.completedReps == 1)

    // 2. 哑铃侧平举 + 顶峰不足提示 + 达标计次
    var latEngine = DumbbellRepEngine(kind: .lateralRaise, workingSide: .bilateral)
    let uprightTorso = TorsoLandmarks2D(
        leftShoulder: pt(0.4, 0.7), rightShoulder: pt(0.6, 0.7),
        leftHip: pt(0.42, 0.35), rightHip: pt(0.58, 0.35)
    )
    _ = latEngine.process(UpperBodyPoseFrame2D(
        timestampMs: 0, personCount: 1,
        leftArm: lateralArm(elevationDegrees: 10, sideSign: -1, shoulderX: 0.4),
        rightArm: lateralArm(elevationDegrees: 10, sideSign: 1, shoulderX: 0.6),
        torso: uprightTorso
    ))
    // 仅抬到 60° 即回落 -> 触发 lat_low_height 且不计次
    var sawLowHeight = false
    for (t, ang) in [(200 as Int64, 40.0), (500, 60.0), (800, 35.0), (1_100, 15.0)] {
        let out = latEngine.process(UpperBodyPoseFrame2D(
            timestampMs: t, personCount: 1,
            leftArm: lateralArm(elevationDegrees: ang, sideSign: -1, shoulderX: 0.4),
            rightArm: lateralArm(elevationDegrees: ang, sideSign: 1, shoulderX: 0.6),
            torso: uprightTorso
        ))
        if out.cue?.cueID == .latLowHeight { sawLowHeight = true }
    }
    #expect(sawLowHeight)
    #expect(latEngine.completedReps == 0)

    // 完整抬至 85° 回落 -> 计 1 次
    for (t, ang) in [(1_400 as Int64, 45.0), (1_800, 85.0), (2_100, 60.0), (2_600, 15.0)] {
        _ = latEngine.process(UpperBodyPoseFrame2D(
            timestampMs: t, personCount: 1,
            leftArm: lateralArm(elevationDegrees: ang, sideSign: -1, shoulderX: 0.4),
            rightArm: lateralArm(elevationDegrees: ang, sideSign: 1, shoulderX: 0.6),
            torso: uprightTorso
        ))
    }
    #expect(latEngine.completedReps == 1)

    // 3. 哑铃卧推：顶位 165° -> 底位 85° -> 推回 160°
    var benchEngine = DumbbellRepEngine(kind: .benchPress, workingSide: .bilateral)
    _ = benchEngine.process(UpperBodyPoseFrame2D(timestampMs: 0, personCount: 1, rightArm: armWith(elbowAngleDegrees: 165)))
    var sawElbowFlare = false
    for (t, ang, flare) in [
        (300 as Int64, 130.0, nil as Double?),
        (600, 85.0, 82.0),
        (900, 115.0, nil),
        (1_300, 160.0, nil)
    ] {
        let out = benchEngine.process(UpperBodyPoseFrame2D(
            timestampMs: t, personCount: 1,
            rightArm: armWith(elbowAngleDegrees: ang),
            benchElbowFlareDegrees: flare
        ))
        if out.cue?.cueID == .benchElbowFlare { sawElbowFlare = true }
    }
    #expect(benchEngine.completedReps == 1)
    #expect(sawElbowFlare)
}

@Test func velocityLossCalculatorMatchesRecordingSpecExampleAndRejectsInsufficientData() {
    #expect(VelocityLossCalculator.velocityLossPercent(concentricVelocitiesMetersPerSecond: []) == nil)
    #expect(VelocityLossCalculator.velocityLossPercent(concentricVelocitiesMetersPerSecond: [0.50]) == nil)
    #expect(VelocityLossCalculator.velocityLossPercent(concentricVelocitiesMetersPerSecond: [0.0, -0.3]) == nil)

    // recording.md 示例：同组 0.50、0.39 m/s -> 下降 22%
    let loss = VelocityLossCalculator.velocityLossPercent(concentricVelocitiesMetersPerSecond: [0.50, 0.39])
    #expect(loss != nil)
    if let loss {
        #expect(abs(loss - 22.0) < 0.01)
    }
}
