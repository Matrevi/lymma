import Foundation
import Testing
import TrainingCore

private func legWithKneeAngle(_ degrees: Double, confidence: Double = 0.9) -> LegLandmarks2D {
    let radians = degrees * .pi / 180.0
    let knee = PosePoint2D(x: 0.5, y: 0.5, confidence: confidence)
    let ankle = PosePoint2D(x: 0.5, y: 0.8, confidence: confidence)
    // 向量 v = ankle - knee = (0, 0.3)，按夹角构造 hip 向量 u
    let hip = PosePoint2D(
        x: knee.x + 0.3 * sin(radians),
        y: knee.y + 0.3 * cos(radians),
        confidence: confidence
    )
    return LegLandmarks2D(hip: hip, knee: knee, ankle: ankle)
}

func squatFrame(at ms: Int64, angle: Double, people: Int = 1, confidence: Double = 0.9) -> PoseFrame2D {
    PoseFrame2D(
        timestampMs: ms,
        personCount: people,
        left: legWithKneeAngle(angle, confidence: confidence),
        right: nil
    )
}

@Test func squatEngineCountsSixRepsDropsSeventhHalfRepOnMultiPersonAndTriggers4500msReview() {
    var engine = SquatRepEngine()
    var t: Int64 = 0

    func feed(angle: Double, stepMs: Int64 = 100, people: Int = 1, confidence: Double = 0.9) -> RepEngineUpdate {
        t += stepMs
        return engine.process(squatFrame(at: t, angle: angle, people: people, confidence: confidence))
    }

    // 站立校准（>= 120 ms）
    let c1 = feed(angle: 170)
    #expect(c1 == .calibrating)
    let c2 = feed(angle: 170, stepMs: 150)
    #expect(c2 == .counting(0))

    // 完成 6 次完整深蹲
    for expected in 1...6 {
        _ = feed(angle: 130, stepMs: 150) // descending
        _ = feed(angle: 95, stepMs: 150)  // bottom start
        _ = feed(angle: 92, stepMs: 150)  // bottom dwell >= 120 ms
        _ = feed(angle: 135, stepMs: 150) // ascending
        _ = feed(angle: 168, stepMs: 150) // standing start
        let done = feed(angle: 170, stepMs: 150) // standing dwell >= 120 ms, total = 900 ms
        #expect(done == .counting(expected))
    }
    #expect(engine.completedReps == 6)

    // 第 7 次半程下蹲后出现多人持续 5 秒：必须保留 6 次，丢弃半次且不自动触发待核对
    _ = feed(angle: 130, stepMs: 150)
    _ = feed(angle: 95, stepMs: 150)
    for _ in 0..<25 {
        let paused = feed(angle: 170, stepMs: 200, people: 2)
        #expect(paused == .paused(completed: 6, reason: "multiplePeople"))
    }
    #expect(engine.completedReps == 6)

    // 多人离开后重新校准站稳（不可与中断前拼接成第 7 次）
    let recal = feed(angle: 170, stepMs: 150)
    #expect(recal == .calibrating)
    let ready = feed(angle: 170, stepMs: 150)
    #expect(ready == .counting(6))
    #expect(engine.completedReps == 6)

    // 连续有效静止 4490 ms 仍在组内，达到 4500 ms 触发待核对
    var lastUpdate: RepEngineUpdate = .counting(6)
    for _ in 0..<8 {
        lastUpdate = feed(angle: 170, stepMs: 500) // +4000 ms
        #expect(lastUpdate == .counting(6))
    }
    lastUpdate = feed(angle: 170, stepMs: 490) // +4490 ms
    #expect(lastUpdate == .counting(6))
    lastUpdate = feed(angle: 170, stepMs: 10) // +4500 ms
    #expect(lastUpdate == .suggestReview(completed: 6))

    // 继续本组保留 6 次并要求重新校准
    engine.resumeAfterReview()
    let afterResume = feed(angle: 170, stepMs: 150)
    #expect(afterResume == .calibrating)
    #expect(engine.completedReps == 6)
}

@Test func squatEngineDiscardsHalfRepOnLowConfidenceOrFrameGap() {
    var engine = SquatRepEngine()
    _ = engine.process(squatFrame(at: 0, angle: 170))
    let ready = engine.process(squatFrame(at: 150, angle: 170))
    #expect(ready == .counting(0))

    // 下蹲途中置信度低于 0.55
    _ = engine.process(squatFrame(at: 300, angle: 120))
    let lowConf = engine.process(squatFrame(at: 450, angle: 95, confidence: 0.40))
    #expect(lowConf == .paused(completed: 0, reason: "lowConfidence"))

    // 恢复站立后帧间隔超过 600 ms
    _ = engine.process(squatFrame(at: 600, angle: 170))
    _ = engine.process(squatFrame(at: 750, angle: 170))
    let gap = engine.process(squatFrame(at: 1500, angle: 170))
    #expect(gap == .paused(completed: 0, reason: "trackingLost"))
    #expect(engine.completedReps == 0)
}

@Test func squatEngineInterruptAndLongReviewResumeDiscardHalfRepWithoutFalseTrackingLost() {
    var engine = SquatRepEngine()
    _ = engine.process(squatFrame(at: 0, angle: 170))
    #expect(engine.process(squatFrame(at: 150, angle: 170)) == .counting(0))

    // 完成 1 次后进入第 2 次半程
    _ = engine.process(squatFrame(at: 300, angle: 130))
    _ = engine.process(squatFrame(at: 450, angle: 95))
    _ = engine.process(squatFrame(at: 600, angle: 92))
    _ = engine.process(squatFrame(at: 750, angle: 135))
    _ = engine.process(squatFrame(at: 900, angle: 168))
    #expect(engine.process(squatFrame(at: 1050, angle: 170)) == .counting(1))

    _ = engine.process(squatFrame(at: 1200, angle: 130))
    _ = engine.process(squatFrame(at: 1350, angle: 95))

    // 模拟相机被系统中断 10 秒后恢复：半次必须丢弃，且首帧直接进入校准而非误报 trackingLost
    engine.interrupt()
    #expect(engine.completedReps == 1)
    #expect(engine.process(squatFrame(at: 11_350, angle: 170)) == .calibrating)
    #expect(engine.process(squatFrame(at: 11_500, angle: 170)) == .counting(1))
    #expect(engine.completedReps == 1)

    // 模拟在待核对界面停留 10 秒后继续本组：首帧正常校准，不误报 trackingLost
    engine.resumeAfterReview()
    #expect(engine.process(squatFrame(at: 21_500, angle: 170)) == .calibrating)
    #expect(engine.process(squatFrame(at: 21_650, angle: 170)) == .counting(1))
}

@Test func squatEngineEmitsPostureCorrectionCuesAndRespectsDiscomfortMute() {
    var engine = SquatRepEngine()
    _ = engine.process(squatFrame(at: 0, angle: 170))
    #expect(engine.process(squatFrame(at: 150, angle: 170)) == .counting(0))

    // 1. 浅蹲回弹（125° 未达 105° 即站起）-> 不计次并产出 squatShallowDepth
    _ = engine.process(squatFrame(at: 300, angle: 135))
    _ = engine.process(squatFrame(at: 450, angle: 125))
    _ = engine.process(squatFrame(at: 600, angle: 165))
    #expect(engine.completedReps == 0)
    #expect(engine.latestCue?.cueID == .squatShallowDepth)

    // 冷却期间仍持续跟踪，帧间距保持在 600 ms 以内。
    for ms in stride(from: Int64(750), through: 3_150, by: 150) {
        _ = engine.process(squatFrame(at: ms, angle: 170))
    }
    // 2. 节奏过快（总时长 700 ms < 900 ms 但 >= 550 ms）-> 计 1 次且产出 squatTooFast 与 repSummaries
    _ = engine.process(squatFrame(at: 3_300, angle: 130))
    _ = engine.process(squatFrame(at: 3_450, angle: 95))
    _ = engine.process(squatFrame(at: 3_600, angle: 92))
    _ = engine.process(squatFrame(at: 3_750, angle: 135))
    _ = engine.process(squatFrame(at: 3_850, angle: 165))
    #expect(engine.process(squatFrame(at: 4_000, angle: 168)) == .counting(1))
    #expect(engine.latestCue?.cueID == .squatTooFast)
    #expect(engine.repSummaries.count == 1)
    #expect(engine.repSummaries.first?.triggeredCues.contains(.squatTooFast) == true)

    // 3. 正面双侧可见且双膝明显内扣（膝间距 0.10 < 踝间距 0.30 * 0.78）-> squatKneeInward
    let leftValgus = LegLandmarks2D(
        hip: PosePoint2D(x: 0.35, y: 0.40, confidence: 0.9),
        knee: PosePoint2D(x: 0.45, y: 0.55, confidence: 0.9),
        ankle: PosePoint2D(x: 0.35, y: 0.80, confidence: 0.9)
    )
    let rightValgus = LegLandmarks2D(
        hip: PosePoint2D(x: 0.65, y: 0.40, confidence: 0.9),
        knee: PosePoint2D(x: 0.55, y: 0.55, confidence: 0.9),
        ankle: PosePoint2D(x: 0.65, y: 0.80, confidence: 0.9)
    )
    _ = engine.process(PoseFrame2D(timestampMs: 4_150, personCount: 1, left: leftValgus, right: rightValgus))
    // 仍在冷却期内不重复播报，超过 2500 ms 后（6700 ms）在同帧内触发膝盖内扣提示
    engine.reset()
    _ = engine.process(squatFrame(at: 0, angle: 170))
    _ = engine.process(squatFrame(at: 150, angle: 170))
    _ = engine.process(PoseFrame2D(timestampMs: 300, personCount: 1, left: leftValgus, right: rightValgus))
    _ = engine.process(PoseFrame2D(timestampMs: 450, personCount: 1, left: leftValgus, right: rightValgus))
    #expect(engine.latestCue?.cueID == .squatKneeInward)

    // 4. 开启不适自评熔断后，不再产出任何纠偏提示
    engine.setUserReportedDiscomfort(true)
    _ = engine.process(squatFrame(at: 3_200, angle: 170))
    _ = engine.process(squatFrame(at: 3_350, angle: 130))
    _ = engine.process(squatFrame(at: 3_500, angle: 165))
    #expect(engine.latestCue == nil)
}
