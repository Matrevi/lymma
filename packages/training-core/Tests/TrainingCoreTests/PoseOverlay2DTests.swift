import Foundation
import Testing
@testable import TrainingCore

@Test func poseOverlayExtractsAll14JointsAndPicksHigherConfidenceDuplicates() {
    let legs = PoseFrame2D(
        timestampMs: 120,
        personCount: 1,
        left: LegLandmarks2D(
            hip: PosePoint2D(x: 0.42, y: 0.50, confidence: 0.90),
            knee: PosePoint2D(x: 0.42, y: 0.30, confidence: 0.88),
            ankle: PosePoint2D(x: 0.42, y: 0.12, confidence: 0.30)
        ),
        right: LegLandmarks2D(
            hip: PosePoint2D(x: 0.58, y: 0.50, confidence: 0.60),
            knee: PosePoint2D(x: 0.58, y: 0.30, confidence: 0.85),
            ankle: PosePoint2D(x: 0.58, y: 0.12, confidence: 0.80)
        )
    )
    let upper = UpperBodyPoseFrame2D(
        timestampMs: 120,
        personCount: 1,
        leftArm: ArmLandmarks2D(
            shoulder: PosePoint2D(x: 0.40, y: 0.72, confidence: 0.92),
            elbow: PosePoint2D(x: 0.36, y: 0.58, confidence: 0.89),
            wrist: PosePoint2D(x: 0.35, y: 0.46, confidence: 0.86)
        ),
        rightArm: ArmLandmarks2D(
            shoulder: PosePoint2D(x: 0.60, y: 0.72, confidence: 0.91),
            elbow: PosePoint2D(x: 0.64, y: 0.58, confidence: 0.88),
            wrist: PosePoint2D(x: 0.65, y: 0.46, confidence: 0.87)
        ),
        torso: TorsoLandmarks2D(
            leftShoulder: PosePoint2D(x: 0.39, y: 0.71, confidence: 0.50),
            rightShoulder: PosePoint2D(x: 0.61, y: 0.71, confidence: 0.50),
            leftHip: PosePoint2D(x: 0.41, y: 0.49, confidence: 0.50),
            rightHip: PosePoint2D(x: 0.59, y: 0.51, confidence: 0.95),
            leftEar: PosePoint2D(x: 0.45, y: 0.84, confidence: 0.82),
            rightEar: PosePoint2D(x: 0.55, y: 0.84, confidence: 0.81)
        )
    )

    let snapshot = PoseOverlaySnapshot2D.from(legs: legs, upper: upper, minConfidence: 0.45)
    let byKind = snapshot.jointsByKind()

    #expect(snapshot.joints.count == 14)
    #expect(snapshot.observedJointCount == 13)
    #expect(byKind[.leftAnkle]?.status == .unknown)
    #expect(byKind[.leftHip]?.confidence == 0.90)
    #expect(byKind[.rightHip]?.confidence == 0.95)
    #expect(byKind[.leftShoulder]?.confidence == 0.92)
    #expect(!snapshot.hasAttentionJoints)
}

@Test func poseOverlayHighlightsAttentionJointsAndExpiresAfterValidityWindow() {
    let legs = PoseFrame2D(
        timestampMs: 1_000,
        personCount: 1,
        left: LegLandmarks2D(
            hip: PosePoint2D(x: 0.42, y: 0.52, confidence: 0.95),
            knee: PosePoint2D(x: 0.46, y: 0.32, confidence: 0.95),
            ankle: PosePoint2D(x: 0.40, y: 0.12, confidence: 0.95)
        ),
        right: LegLandmarks2D(
            hip: PosePoint2D(x: 0.58, y: 0.52, confidence: 0.95),
            knee: PosePoint2D(x: 0.54, y: 0.32, confidence: 0.95),
            ankle: PosePoint2D(x: 0.60, y: 0.12, confidence: 0.95)
        )
    )
    let upper = UpperBodyPoseFrame2D(timestampMs: 1_000, personCount: 1)
    let cue = CoachingCue(
        cueID: .squatKneeInward,
        side: "bilateral",
        repIndex: 2,
        evidence: "knee_ankle_ratio_60pct",
        issuedAtMs: 900,
        validityMs: 2_500
    )

    let active = PoseOverlaySnapshot2D.from(legs: legs, upper: upper, activeCue: cue)
    let activeByKind = active.jointsByKind()
    #expect(active.hasAttentionJoints)
    #expect(active.activeCueID == .squatKneeInward)
    #expect(activeByKind[.leftKnee]?.status == .attention)
    #expect(activeByKind[.rightKnee]?.status == .attention)
    #expect(activeByKind[.leftAnkle]?.status == .attention)
    #expect(activeByKind[.leftHip]?.status == .observed)

    let lateLegs = PoseFrame2D(timestampMs: 4_000, personCount: 1, left: legs.left, right: legs.right)
    let lateUpper = UpperBodyPoseFrame2D(timestampMs: 4_000, personCount: 1)
    let expired = PoseOverlaySnapshot2D.from(legs: lateLegs, upper: lateUpper, activeCue: cue)
    #expect(!expired.hasAttentionJoints)
    #expect(expired.activeCueID == nil)
    #expect(expired.jointsByKind()[.leftKnee]?.status == .observed)
}

@Test func poseOverlayClearsSkeletonWhenZeroOrMultiplePeopleDetected() {
    let leg = LegLandmarks2D(
        hip: PosePoint2D(x: 0.5, y: 0.6, confidence: 0.95),
        knee: PosePoint2D(x: 0.5, y: 0.4, confidence: 0.95),
        ankle: PosePoint2D(x: 0.5, y: 0.2, confidence: 0.95)
    )
    let multi = PoseOverlaySnapshot2D.from(
        legs: PoseFrame2D(timestampMs: 500, personCount: 2, left: leg, right: nil),
        upper: UpperBodyPoseFrame2D(timestampMs: 500, personCount: 2)
    )
    #expect(multi.joints.isEmpty)
    #expect(multi.personCount == 2)
    #expect(multi.observedJointCount == 0)
}

@Test func poseOverlayMapsAllCoachingCueRegionsCorrectly() {
    let elbowCue = CoachingCue(cueID: .curlElbowDrift, side: "right", repIndex: 1, evidence: "drift", issuedAtMs: 0)
    #expect(PoseOverlaySnapshot2D.attentionJoints(for: elbowCue) == [.rightShoulder, .rightElbow, .rightWrist])

    let wristCue = CoachingCue(cueID: .rowWristCurl, side: "left", repIndex: 1, evidence: "wrist", issuedAtMs: 0)
    #expect(PoseOverlaySnapshot2D.attentionJoints(for: wristCue) == [.leftElbow, .leftWrist])

    let shoulderCue = CoachingCue(cueID: .latShrug, side: "bilateral", repIndex: 1, evidence: "shrug", issuedAtMs: 0)
    #expect(PoseOverlaySnapshot2D.attentionJoints(for: shoulderCue) == [.leftShoulder, .rightShoulder, .leftEar, .rightEar])

    let torsoCue = CoachingCue(cueID: .curlTorsoSwing, side: "right", repIndex: 1, evidence: "swing", issuedAtMs: 0)
    #expect(PoseOverlaySnapshot2D.attentionJoints(for: torsoCue) == [.leftShoulder, .rightShoulder, .leftHip, .rightHip])

    let squatSymCue = CoachingCue(cueID: .squatAsymmetry, side: "bilateral", repIndex: 1, evidence: "asym", issuedAtMs: 0)
    #expect(PoseOverlaySnapshot2D.attentionJoints(for: squatSymCue).contains(.leftKnee))
    #expect(PoseOverlaySnapshot2D.attentionJoints(for: squatSymCue).contains(.rightKnee))
}

@Test func poseOverlayProjectionMatchesResizeAspectFillForTallAndWideContainers() {
    // 1. 细长竖屏（430 x 932，viewAspect = 0.461 < 9/16 = 0.5625）：按高度铺满、左右居中裁切
    let tallCenter = PoseOverlaySnapshot2D.project(
        normalizedX: 0.5,
        normalizedY: 0.5,
        imageAspectRatio: 9.0 / 16.0,
        containerWidth: 430,
        containerHeight: 932
    )
    #expect(abs(tallCenter.x - 215.0) < 0.01)
    #expect(abs(tallCenter.y - 466.0) < 0.01)

    let tallTop = PoseOverlaySnapshot2D.project(
        normalizedX: 0.5,
        normalizedY: 1.0,
        imageAspectRatio: 9.0 / 16.0,
        containerWidth: 430,
        containerHeight: 932
    )
    #expect(abs(tallTop.y - 0.0) < 0.01)

    // 2. 较宽弹层（430 x 700，viewAspect = 0.614 > 0.5625）：按宽度铺满、上下居中裁切
    let wideCenter = PoseOverlaySnapshot2D.project(
        normalizedX: 0.5,
        normalizedY: 0.5,
        imageAspectRatio: 9.0 / 16.0,
        containerWidth: 430,
        containerHeight: 700
    )
    #expect(abs(wideCenter.x - 215.0) < 0.01)
    #expect(abs(wideCenter.y - 350.0) < 0.01)

    let wideLeft = PoseOverlaySnapshot2D.project(
        normalizedX: 0.0,
        normalizedY: 0.5,
        imageAspectRatio: 9.0 / 16.0,
        containerWidth: 430,
        containerHeight: 700
    )
    #expect(abs(wideLeft.x - 0.0) < 0.01)
}
