import Foundation
import Testing
import TrainingCore
@testable import LymmaPhone

private actor FakePoseSource: PoseFrameSource {
    private var continuation: AsyncStream<PoseStreamEvent>.Continuation?
    private(set) var stopped = false

    func start(frontCamera: Bool) async -> AsyncStream<PoseStreamEvent> {
        stopped = false
        let (stream, cont) = AsyncStream<PoseStreamEvent>.makeStream()
        continuation = cont
        return stream
    }

    func emit(_ event: PoseStreamEvent) {
        continuation?.yield(event)
    }

    func stop() async {
        stopped = true
        continuation?.finish()
        continuation = nil
    }
}

private func fakePoseFrame(at ms: Int64, angle: Double, people: Int = 1) -> PoseFrame2D {
    let radians = angle * .pi / 180.0
    let knee = PosePoint2D(x: 0.5, y: 0.5, confidence: 0.95)
    let ankle = PosePoint2D(x: 0.5, y: 0.8, confidence: 0.95)
    let hip = PosePoint2D(
        x: knee.x + 0.3 * sin(radians),
        y: knee.y + 0.3 * cos(radians),
        confidence: 0.95
    )
    return PoseFrame2D(
        timestampMs: ms,
        personCount: people,
        left: LegLandmarks2D(hip: hip, knee: knee, ankle: ankle),
        right: nil
    )
}

@Test func counterEmitsCalibrationPauseReviewAndPreservesSetIDOnResume() async throws {
    let source = FakePoseSource()
    let fixedNow = Date(timeIntervalSince1970: 1_766_044_800)
    let counter = VisionPhoneCounter(source: source, now: { fixedNow })

    let stream = await counter.start(exerciseID: "bodyweight-squat", frontCamera: true)
    var iterator = stream.makeAsyncIterator()

    // 订阅即收到初始校准状态
    let initial = await iterator.next()
    if case .calibrating = initial {} else {
        Issue.record("预期初始状态为 calibrating")
    }

    // 站稳校准 + 完成 1 次深蹲，等待状态机确认 counting(1)
    await source.emit(.frame(fakePoseFrame(at: 0, angle: 170)))
    await source.emit(.frame(fakePoseFrame(at: 150, angle: 170)))
    await source.emit(.frame(fakePoseFrame(at: 300, angle: 130)))
    await source.emit(.frame(fakePoseFrame(at: 450, angle: 95)))
    await source.emit(.frame(fakePoseFrame(at: 600, angle: 92)))
    await source.emit(.frame(fakePoseFrame(at: 750, angle: 135)))
    await source.emit(.frame(fakePoseFrame(at: 900, angle: 168)))
    await source.emit(.frame(fakePoseFrame(at: 1050, angle: 170)))

    var reachedOneRep = false
    while let state = await iterator.next() {
        if case .counting(1) = state {
            reachedOneRep = true
            break
        }
    }
    #expect(reachedOneRep)

    // 多人入镜触发暂停，保留已完成 1 次
    await source.emit(.frame(fakePoseFrame(at: 1200, angle: 170, people: 2)))
    var sawMultiPersonPause = false
    while let state = await iterator.next() {
        if case .paused(completed: 1, reason: "multiplePeople") = state {
            sawMultiPersonPause = true
            break
        }
    }
    #expect(sawMultiPersonPause)

    // 手动结束生成草稿
    await counter.finishSet()
    var sawReviewDraft: SetDraft?
    while let state = await iterator.next() {
        if case .review(let draft) = state {
            sawReviewDraft = draft
            break
        }
    }
    let firstDraft = try #require(sawReviewDraft)
    #expect(firstDraft.detectedReps == 1)
    #expect(firstDraft.exerciseID == "bodyweight-squat")

    // 继续本组保留原 setID，再次手动结束仍沿用相同 setID
    await counter.resume(setID: firstDraft.setID)
    var sawRecalibrating = false
    while let state = await iterator.next() {
        if case .calibrating = state {
            sawRecalibrating = true
            break
        }
    }
    #expect(sawRecalibrating)

    await counter.finishSet()
    var resumedDraft: SetDraft?
    while let state = await iterator.next() {
        if case .review(let draft) = state {
            resumedDraft = draft
            break
        }
    }
    let secondDraft = try #require(resumedDraft)
    #expect(secondDraft.setID == firstDraft.setID)
    #expect(secondDraft.detectedReps == 1)

    await counter.stop()
    #expect(await source.stopped)
}

@Test func counterReportsDeniedPermissionAndRejectsUnsupportedExercise() async {
    let source = FakePoseSource()
    let counter = VisionPhoneCounter(source: source)

    let deniedStream = await counter.start(exerciseID: "bodyweight-squat", frontCamera: false)
    var deniedIter = deniedStream.makeAsyncIterator()
    _ = await deniedIter.next() // calibrating
    await source.emit(.failed(.denied))
    let failureState = await deniedIter.next()
    if case .failed(.denied) = failureState {} else {
        Issue.record("预期权限拒绝返回 failed(.denied)")
    }

    let unsupportedStream = await counter.start(exerciseID: "unknown-exercise", frontCamera: true)
    var unsupportedIter = unsupportedStream.makeAsyncIterator()
    let invalidState = await unsupportedIter.next()
    if case .failed(.invalidInput) = invalidState {} else {
        Issue.record("预期不支持的相机动作返回 failed(.invalidInput)")
    }
}

@Test func counterBindsLinkedSessionAndDiscardsHalfRepOnSystemInterruption() async throws {
    let source = FakePoseSource()
    let fixedNow = Date(timeIntervalSince1970: 1_766_044_800)
    let linkedSession = UUID()
    let counter = VisionPhoneCounter(source: source, now: { fixedNow })
    await counter.bindSession(linkedSession)

    let stream = await counter.start(exerciseID: "bodyweight-squat", frontCamera: false)
    var iterator = stream.makeAsyncIterator()
    _ = await iterator.next() // calibrating

    // 完成 1 次后进入第 2 次半程下蹲
    await source.emit(.frame(fakePoseFrame(at: 0, angle: 170)))
    await source.emit(.frame(fakePoseFrame(at: 150, angle: 170)))
    await source.emit(.frame(fakePoseFrame(at: 300, angle: 130)))
    await source.emit(.frame(fakePoseFrame(at: 450, angle: 95)))
    await source.emit(.frame(fakePoseFrame(at: 600, angle: 92)))
    await source.emit(.frame(fakePoseFrame(at: 750, angle: 135)))
    await source.emit(.frame(fakePoseFrame(at: 900, angle: 168)))
    await source.emit(.frame(fakePoseFrame(at: 1050, angle: 170)))
    while let state = await iterator.next() {
        if case .counting(1) = state { break }
    }

    // 第 2 次半程触发系统相机中断
    await source.emit(.frame(fakePoseFrame(at: 1200, angle: 130)))
    await source.emit(.frame(fakePoseFrame(at: 1350, angle: 95)))
    await source.emit(.interrupted("cameraBackgrounded"))

    var sawInterrupted = false
    while let state = await iterator.next() {
        if case .paused(completed: 1, reason: "cameraBackgrounded") = state {
            sawInterrupted = true
            break
        }
    }
    #expect(sawInterrupted)

    // 恢复站立后不可拼接中断前半次，仍为 1 次
    await source.emit(.frame(fakePoseFrame(at: 12_000, angle: 170)))
    await source.emit(.frame(fakePoseFrame(at: 12_150, angle: 170)))
    var stayedAtOne = false
    while let state = await iterator.next() {
        if case .counting(1) = state {
            stayedAtOne = true
            break
        }
    }
    #expect(stayedAtOne)

    // 冻结草稿必须携带绑定的 sessionID
    await counter.finishSet()
    var draft: SetDraft?
    while let state = await iterator.next() {
        if case .review(let item) = state {
            draft = item
            break
        }
    }
    let confirmedDraft = try #require(draft)
    #expect(confirmedDraft.sessionID == linkedSession)
    #expect(confirmedDraft.detectedReps == 1)

    await counter.stop()
}

@Test func counterDrivesDumbbellBicepCurlAndEmitsCoachingCueStream() async throws {
    let source = FakePoseSource()
    let counter = VisionPhoneCounter(source: source)
    await counter.setWorkingSide(.right)

    let cues = await counter.coachingCues()
    let stream = await counter.start(exerciseID: "dumbbell_bicep_curl", frontCamera: false)
    var stateIter = stream.makeAsyncIterator()
    var cueIter = cues.makeAsyncIterator()
    _ = await stateIter.next() // calibrating

    func curlArm(_ elbowAngle: Double, driftDeg: Double = 0) -> ArmLandmarks2D {
        let s = PosePoint2D(x: 0.5, y: 0.7, confidence: 0.95)
        let driftRad = driftDeg * .pi / 180.0
        let e = PosePoint2D(x: s.x + 0.2 * sin(driftRad), y: s.y - 0.2 * cos(driftRad), confidence: 0.95)
        let uAngle = atan2(s.y - e.y, s.x - e.x)
        let wAngle = uAngle - (elbowAngle * .pi / 180.0)
        let w = PosePoint2D(x: e.x + 0.2 * cos(wAngle), y: e.y + 0.2 * sin(wAngle), confidence: 0.95)
        return ArmLandmarks2D(shoulder: s, elbow: e, wrist: w)
    }

    await source.emit(.upperBodyFrame(UpperBodyPoseFrame2D(timestampMs: 0, personCount: 1, rightArm: curlArm(165))))
    await source.emit(.upperBodyFrame(UpperBodyPoseFrame2D(timestampMs: 250, personCount: 1, rightArm: curlArm(125, driftDeg: 28))))
    await source.emit(.upperBodyFrame(UpperBodyPoseFrame2D(timestampMs: 600, personCount: 1, rightArm: curlArm(48))))
    await source.emit(.upperBodyFrame(UpperBodyPoseFrame2D(timestampMs: 1_000, personCount: 1, rightArm: curlArm(90))))
    await source.emit(.upperBodyFrame(UpperBodyPoseFrame2D(timestampMs: 1_600, personCount: 1, rightArm: curlArm(158))))

    let emittedCue = try #require(await cueIter.next())
    #expect(emittedCue.cueID == .curlElbowDrift)

    var counted = false
    while let state = await stateIter.next() {
        if case .counting(1) = state {
            counted = true
            break
        }
    }
    #expect(counted)
    #expect(await counter.latestRepSummaries().count == 1)

    await counter.stop()
}
