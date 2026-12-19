import Foundation
import TrainingCore

/// 仅由几何角度生成合成 JSONL，避免测试套件依赖被忽略的私人采集文件。
enum SyntheticScenarios {
    static func trace(_ scenario: String) throws -> String {
        var samples: [SyntheticTraceSample] = []
        let exercise: String
        var t: Int64 = 0
        let tilt = TorsoLandmarks2D(leftShoulder: pt(0.4, 0.7), rightShoulder: pt(0.6, 0.8),
                                   leftHip: pt(0.2, 0.35), rightHip: pt(0.4, 0.35))
        let upright = TorsoLandmarks2D(leftShoulder: pt(0.4, 0.7), rightShoulder: pt(0.6, 0.7),
                                      leftHip: pt(0.4, 0.35), rightHip: pt(0.6, 0.35))
        func frame(_ arm: ArmLandmarks2D, left: ArmLandmarks2D? = nil,
                   torso: TorsoLandmarks2D? = nil, wrist: WristPoseSample? = nil,
                   flare: Double? = nil, people: Int = 1, step: Int64 = 300) {
            t += step
            let pose = UpperBodyPoseFrame2D(timestampMs: t, personCount: people, leftArm: left,
                rightArm: arm, torso: torso, wrist: wrist, benchElbowFlareDegrees: flare)
            samples.append(SyntheticTraceSample(offsetMs: t, upperBodyFrame: pose))
        }
        func arm(_ angle: Double) -> ArmLandmarks2D { armWith(elbowAngleDegrees: angle) }
        let bent = WristPoseSample(side: .right, flexionDegrees: 30)
        switch scenario {
        case "bodyweight-squat-clean":
            exercise = "bodyweight-squat"
            let cycle = [130, 95, 92, 135, 168, 170]
            let angles = [170, 170] + cycle + [130, 125, 168, 170] + cycle + Array(repeating: 170, count: 32)
            for angle in angles {
                t += 150
                samples.append(SyntheticTraceSample(offsetMs: t, squatFrame: squatFrame(at: t, angle: Double(angle))))
            }
        case "single-arm-row-scenarios":
            exercise = "single_arm_dumbbell_row"
            func row(_ y: Double) -> ArmLandmarks2D {
                ArmLandmarks2D(shoulder: pt(0.5, 0.6), elbow: pt(0.5, 0.6 + y), wrist: pt(0.5, 0.4))
            }
            frame(row(-0.15))
            for i in 0..<5 {
                frame(row(-0.05), torso: i == 1 ? tilt : nil, wrist: i == 2 ? bent : nil)
                frame(row(i == 3 ? 0.03 : 0.13), step: 400)
                frame(row(0))
                frame(row(-0.06), step: i == 4 ? 150 : 500)
                frame(row(-0.15), step: i == 4 ? 150 : 500)
            }
        case "lateral-raise-scenarios":
            exercise = "dumbbell_lateral_raise"
            func raise(_ degrees: Double, left: Double? = nil, shrug: Bool = false, twist: Bool = false) {
                frame(lateralArm(elevationDegrees: degrees, sideSign: 1, shoulderX: 0.6),
                      left: lateralArm(elevationDegrees: left ?? degrees, sideSign: -1, shoulderX: 0.4),
                      torso: shrug ? tilt : upright, wrist: twist ? WristPoseSample(side: .right, twistDegrees: -35) : nil)
            }
            raise(10)
            for i in 0..<5 {
                raise(40)
                raise(i == 0 ? 60 : 85, left: i == 4 ? 40 : nil, shrug: i == 2, twist: i == 3)
                raise(35)
                raise(10)
            }
        case "bench-press-scenarios":
            exercise = "dumbbell_bench_press"
            frame(arm(165))
            for i in 0..<4 {
                frame(arm(130), wrist: i == 1 ? bent : nil)
                frame(arm(85), left: i == 2 ? arm(165) : nil, torso: upright, flare: i == 3 ? 85 : nil)
                frame(arm(115))
                frame(arm(165))
            }
            frame(arm(130))
            frame(arm(125))
            frame(arm(165))
        case "bicep-curl-scenarios", "bicep-curl-occlusion-and-multiperson":
            exercise = "dumbbell_bicep_curl"
            let interrupted = scenario.hasSuffix("multiperson")
            frame(arm(165))
            if interrupted {
                frame(arm(130))
                frame(arm(48), people: 2)
                frame(arm(165))
                frame(arm(130))
                frame(armWith(elbowAngleDegrees: 48, conf: 0.1))
                frame(arm(165))
            }
            for i in 0..<(interrupted ? 2 : 5) {
                frame(armWith(elbowAngleDegrees: 130, upperArmForwardDegrees: !interrupted && i == 1 ? 28 : 0))
                frame(arm(48), torso: i == 2 ? tilt : nil, step: 400)
                frame(arm(75), wrist: WristPoseSample(side: interrupted ? .left : .right,
                                                      twistDegrees: interrupted || i == 3 ? 10 : 35))
                frame(arm(120), step: i == 4 ? 100 : 400)
                frame(arm(165), step: i == 4 ? 100 : 400)
            }
        default: throw TraceReplayError.emptyTrace
        }
        if let last = samples.last?.upperBodyFrame, let right = last.rightArm {
            for _ in 0..<11 { frame(right, left: last.leftArm, torso: last.torso, step: 500) }
        }
        let header = SyntheticTraceHeader(exerciseID: exercise, scenario: scenario, originUTC: "2026-12-18T08:00:00Z")
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let lines = try [encoder.encode(header)] + samples.map { try encoder.encode($0) }
        return lines.map { String(decoding: $0, as: UTF8.self) }.joined(separator: "\n")
    }
}
