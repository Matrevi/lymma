import Testing
import TrainingCore

private let upright = TorsoLandmarks2D(rightShoulder: pt(0.5, 0.7), rightHip: pt(0.5, 0.35))
private let horizontal = TorsoLandmarks2D(rightShoulder: pt(0.5, 0.45), rightHip: pt(0.8, 0.45))

private func detect(_ arms: [ArmLandmarks2D], torso: TorsoLandmarks2D?, left: Bool = false) -> AutomaticRepEngine {
    var engine = AutomaticRepEngine()
    for (index, arm) in arms.enumerated() {
        let time = Int64(index * 400)
        let upper = UpperBodyPoseFrame2D(timestampMs: time, personCount: 1, leftArm: left ? arm : nil,
                                         rightArm: left ? nil : arm, torso: torso)
        _ = engine.process(legs: squatFrame(at: time, angle: 170), upper: upper)
    }
    return engine
}

@Test func automaticCounterKeepsFirstSquatAndLocksOnlyAfterCompleteCycle() {
    var engine = AutomaticRepEngine()
    for (index, angle) in [170.0, 170, 130, 95, 92, 135, 168, 170].enumerated() {
        #expect(engine.exerciseID == nil)
        let time = Int64(index * 150)
        _ = engine.process(legs: squatFrame(at: time, angle: angle),
                           upper: UpperBodyPoseFrame2D(timestampMs: time, personCount: 1))
    }
    #expect(engine.exerciseID == ExerciseCatalog.bodyweightSquatID)
    #expect(engine.completedReps == 1)
    engine.interrupt()
    #expect(engine.completedReps == 1)
}

@Test func automaticCounterSeparatesCurlFromPressAndHandlesEitherArm() {
    let curls = [165.0, 125, 48, 90, 158].map { armWith(elbowAngleDegrees: $0) }
    let presses = [165.0, 130, 85, 115, 160].map {
        armWith(elbowAngleDegrees: $0, upperArmForwardDegrees: 160, shoulderY: 0.45)
    }
    for left in [true, false] {
        let curl = detect(curls, torso: upright, left: left)
        #expect(curl.exerciseID == DumbbellRepEngine.Kind.bicepCurl.rawValue)
        #expect(curl.completedReps == 1)
        let press = detect(presses, torso: horizontal, left: left)
        #expect(press.exerciseID == DumbbellRepEngine.Kind.benchPress.rawValue)
        #expect(press.completedReps == 1)
    }
    #expect(detect(curls, torso: nil).exerciseID == nil)
    #expect(detect(presses, torso: upright).exerciseID == nil)
    #expect(detect(curls, torso: horizontal).exerciseID == nil)
}

@Test func automaticCounterDistinguishesStraightArmRaiseAndBentOverRow() {
    let raises = [10.0, 45, 85, 60, 15].map { lateralArm(elevationDegrees: $0, sideSign: 1, shoulderX: 0.5) }
    let raise = detect(raises, torso: upright)
    #expect(raise.exerciseID == DumbbellRepEngine.Kind.lateralRaise.rawValue)
    #expect(raise.completedReps == 1)
    let rows = [-0.15, -0.05, 0.05, 0.01, -0.06, -0.14].map {
        ArmLandmarks2D(shoulder: pt(0.5, 0.45), elbow: pt(0.57, 0.45 + $0), wrist: pt(0.57, 0.26 + $0))
    }
    let row = detect(rows, torso: horizontal, left: true)
    #expect(row.exerciseID == DumbbellRepEngine.Kind.singleArmRow.rawValue)
    #expect(row.completedReps == 1)
    #expect(detect(rows, torso: upright).exerciseID == nil)
}

@Test func automaticCounterDropsInterruptedObscuredAndAmbiguousReps() {
    for interruption in 0..<4 {
        var engine = AutomaticRepEngine()
        for (index, angle) in [165.0, 125, 48, 90, 158].enumerated() {
            let time = Int64(index * 400)
            if index == 3 && interruption == 0 { engine.interrupt() }
            let people = index == 2 && interruption == 1 ? 2 : 1
            let right = armWith(elbowAngleDegrees: angle, conf: index == 2 && interruption == 2 ? 0.1 : 0.9)
            let left = lateralArm(elevationDegrees: [10, 45, 85, 60, 15][index], sideSign: -1, shoulderX: 0.4)
            let upper = UpperBodyPoseFrame2D(timestampMs: time, personCount: people,
                                             leftArm: interruption == 3 ? left : nil, rightArm: right, torso: upright)
            _ = engine.process(legs: squatFrame(at: time, angle: 170, people: people), upper: upper)
        }
        #expect(engine.exerciseID == nil)
        #expect(engine.completedReps == 0)
    }
}
