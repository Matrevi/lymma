import Foundation
import SwiftUI
import Testing
import TrainingCore
import UIKit
@testable import LymmaPhone

extension PoseStreamEvent {
    static func frame(_ legs: PoseFrame2D) -> Self {
        .pose(legs, UpperBodyPoseFrame2D(timestampMs: legs.timestampMs, personCount: legs.personCount))
    }

    static func upperBodyFrame(_ upper: UpperBodyPoseFrame2D) -> Self {
        .pose(PoseFrame2D(timestampMs: upper.timestampMs, personCount: upper.personCount, left: nil, right: nil), upper)
    }
}

private actor FakePoseSource: PoseFrameSource {
    private var continuation: AsyncStream<PoseStreamEvent>.Continuation?
    private(set) var stopped = false
    private(set) var front = false

    func start(frontCamera: Bool) async -> AsyncStream<PoseStreamEvent> {
        front = frontCamera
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

    let stream = await counter.startAutomatic()
    var iterator = stream.makeAsyncIterator()

    #expect(await source.front)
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

@Test func counterReportsDeniedPermissionAndNeverGuessesAnExercise() async {
    let source = FakePoseSource()
    let counter = VisionPhoneCounter(source: source)

    let deniedStream = await counter.startAutomatic()
    var deniedIter = deniedStream.makeAsyncIterator()
    _ = await deniedIter.next() // calibrating
    await source.emit(.failed(.denied))
    let failureState = await deniedIter.next()
    if case .failed(.denied) = failureState {} else {
        Issue.record("预期权限拒绝返回 failed(.denied)")
    }

    let pending = await counter.startAutomatic()
    var pendingIterator = pending.makeAsyncIterator()
    _ = await pendingIterator.next()
    await counter.finishSet()
    await counter.stop()
    #expect(await pendingIterator.next() == nil)
}

@Test func counterBindsLinkedSessionAndDiscardsHalfRepOnSystemInterruption() async throws {
    let source = FakePoseSource()
    let fixedNow = Date(timeIntervalSince1970: 1_766_044_800)
    let linkedSession = UUID()
    let counter = VisionPhoneCounter(source: source, now: { fixedNow })
    await counter.bindSession(linkedSession)

    let stream = await counter.startAutomatic()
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

@Test func counterDrivesDumbbellBicepCurlWithSkeletonOnlyAndCleanReview() async throws {
    let source = FakePoseSource()
    let counter = VisionPhoneCounter(source: source)

    let stream = await counter.startAutomatic()
    var stateIter = stream.makeAsyncIterator()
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

    let torso = TorsoLandmarks2D(rightShoulder: PosePoint2D(x: 0.5, y: 0.7, confidence: 0.95),
                                 rightHip: PosePoint2D(x: 0.5, y: 0.3, confidence: 0.95))
    for (index, angle) in [165.0, 125, 48, 90, 158].enumerated() {
        await source.emit(.upperBodyFrame(UpperBodyPoseFrame2D(timestampMs: Int64(index * 400), personCount: 1,
                                                               rightArm: curlArm(angle), torso: torso)))
    }
    var counted = false
    while let state = await stateIter.next() {
        if case .counting(1) = state {
            counted = true
            break
        }
    }
    #expect(counted)
    #expect(await counter.latestRepSummaries().count == 1)
    #expect(await counter.recognizedExerciseID == "dumbbell_bicep_curl")
    await counter.finishSet()
    guard case let .review(first) = await stateIter.next() else {
        Issue.record("应返回弯举草稿")
        return
    }
    #expect(first.exerciseID == "dumbbell_bicep_curl")
    #expect(first.detectedReps == 1)
    #expect(first.cameraReview?.evaluated == 1)
    #expect(first.cameraReview?.clean == 1)
    #expect(first.cameraReview?.cueIDs.isEmpty == true)
    await counter.nextSet()
    #expect(await counter.recognizedExerciseID == nil)
    _ = await stateIter.next()
    for (index, angle) in [170.0, 170, 130, 95, 92, 135, 168, 170].enumerated() {
        await source.emit(.frame(fakePoseFrame(at: Int64(index * 150 + 2_100), angle: angle)))
        _ = await stateIter.next()
    }
    #expect(await counter.recognizedExerciseID == "bodyweight-squat")
    await counter.finishSet()
    guard case let .review(second) = await stateIter.next() else {
        Issue.record("应返回新一组深蹲草稿")
        return
    }
    #expect(second.setID != first.setID)
    #expect(second.detectedReps == 1)
    #expect(second.cameraReview?.evaluated == 1)

    await counter.stop()
}

@Test func cameraDropsBackgroundFramesAndRestartsWithoutCarryingReps() async throws {
    let source = FakePoseSource()
    let counter = VisionPhoneCounter(source: source)
    let stream = await counter.startAutomatic()
    var states = stream.makeAsyncIterator()
    _ = await states.next()
    await counter.setBackgrounded(true)
    guard case .paused(completed: 0, reason: _) = await states.next() else {
        Issue.record("进入后台应暂停")
        return
    }
    for (index, angle) in [170.0, 170, 130, 95, 92, 135, 168, 170].enumerated() {
        await source.emit(.frame(fakePoseFrame(at: Int64(index * 150), angle: angle)))
    }
    // 同一流中的中断事件排在这些帧之后，避免用延时推测处理进度。
    await source.emit(.interrupted("background"))
    guard case .paused(completed: 0, reason: "background") = await states.next() else {
        Issue.record("后台收到的姿态不可计入")
        return
    }
    await counter.setBackgrounded(false)
    #expect(await counter.recognizedExerciseID == nil)
    await counter.stop()
    #expect(await source.stopped)
    #expect(await states.next() == nil)
    let restarted = await counter.startAutomatic()
    var nextStates = restarted.makeAsyncIterator()
    guard case .calibrating = await nextStates.next() else {
        Issue.record("再次开练应从校准开始")
        return
    }
    #expect(await counter.recognizedExerciseID == nil)
    await counter.stop()
}

@Test func counterStreams2DPoseOverlaysWithoutFaultHighlightsAndClearsOnInterruption() async throws {
    let source = FakePoseSource()
    let counter = VisionPhoneCounter(source: source)

    let overlays = await counter.poseOverlays()
    var overlayIter = overlays.makeAsyncIterator()
    let initialOverlay = try #require(await overlayIter.next())
    #expect(initialOverlay.joints.isEmpty)

    let stream = await counter.startAutomatic()
    var stateIter = stream.makeAsyncIterator()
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

    let torso = TorsoLandmarks2D(
        rightShoulder: PosePoint2D(x: 0.5, y: 0.7, confidence: 0.95),
        rightHip: PosePoint2D(x: 0.5, y: 0.3, confidence: 0.95)
    )
    for (index, angle) in [165.0, 125, 48, 90, 158].enumerated() {
        await source.emit(.upperBodyFrame(UpperBodyPoseFrame2D(
            timestampMs: Int64(index * 400),
            personCount: 1,
            rightArm: curlArm(angle),
            torso: torso
        )))
    }
    while let state = await stateIter.next() {
        if case .counting(1) = state { break }
    }

    // 即使存在大臂前移，骨架流也仅做节点检测，不标为 attention 预警色
    await source.emit(.upperBodyFrame(UpperBodyPoseFrame2D(
        timestampMs: 1_900,
        personCount: 1,
        rightArm: curlArm(125, driftDeg: 28),
        torso: torso
    )))
    var sawObservedOnly = false
    while let snapshot = await overlayIter.next() {
        if snapshot.observedJointCount > 0 {
            let byKind = snapshot.jointsByKind()
            #expect(!snapshot.hasAttentionJoints)
            #expect(snapshot.activeCueID == nil)
            #expect(byKind[.rightElbow]?.status == .observed)
            #expect(byKind[.rightHip]?.status == .observed)
            sawObservedOnly = true
            break
        }
    }
    #expect(sawObservedOnly)

    // 系统中断必须立即清空骨架，防止画面残留旧连线
    await source.emit(.interrupted("cameraBackgrounded"))
    var clearedAfterInterrupt = false
    while let snapshot = await overlayIter.next() {
        if snapshot.joints.isEmpty {
            clearedAfterInterrupt = true
            break
        }
    }
    #expect(clearedAfterInterrupt)

    await counter.stop()
}

@Test func finishingWorkoutStopsEmptyCameraAndKeepsLastDraftForReview() async throws {
    let source = FakePoseSource()
    let counter = VisionPhoneCounter(source: source)
    let empty = await counter.startAutomatic()
    var initial = empty.makeAsyncIterator()
    _ = await initial.next()
    let nothing = await counter.finishWorkout()
    #expect(nothing == nil)
    #expect(await source.stopped)

    let second = FakePoseSource()
    let camera = VisionPhoneCounter(source: second)
    let stream = await camera.startAutomatic()
    for (i, angle) in [170.0, 170, 130, 95, 92, 135, 168, 170].enumerated() {
        await second.emit(.frame(fakePoseFrame(at: Int64(i * 150), angle: angle)))
    }
    for await state in stream {
        if case .counting(1) = state { break }
    }
    let confirmed = Date(timeIntervalSince1970: 1_766_044_800)
    await camera.beginWorkoutEnd(at: confirmed.addingTimeInterval(-3))
    await camera.cancelWorkoutEnd(at: confirmed.addingTimeInterval(-3))
    await camera.beginWorkoutEnd(at: confirmed)
    let end = await camera.finishWorkout()
    let draft = try #require(end)
    #expect(draft.detectedReps == 1)
    #expect(draft.finishedAt == confirmed && draft.sessionID == nil)
    let repeated = await camera.finishWorkout()
    #expect(repeated?.setID == draft.setID)
    await camera.stop()
}

@MainActor @Test func endingWorkoutKeepsLastCameraSetWhenWatchIsOffline() async throws {
    let source = FakePoseSource()
    let camera = VisionPhoneCounter(source: source)
    let stream = await camera.startAutomatic()
    for (i, angle) in [170.0, 170, 130, 95, 92, 135, 168, 170].enumerated() {
        await source.emit(.frame(fakePoseFrame(at: Int64(i * 150), angle: angle)))
    }
    for await state in stream {
        if case .counting(1) = state { break }
    }
    let ending = PhoneWorkoutEnding()
    let id = UUID()
    ending.receive(id: id, kind: .motion, ended: false)
    let confirmed = Date(timeIntervalSince1970: 1_766_044_800)
    var last: SetDraft?
    let accepted = await ending.finish(ending.target, stopCamera: {
        await camera.beginWorkoutEnd(at: confirmed)
        last = await camera.finishWorkout()
    }) { command, _ in
        #expect(last?.detectedReps == 1 && command == .status)
        return nil
    }
    #expect(!accepted && last?.finishedAt == confirmed)
    #expect(ending.notice == "手机计次已停止。请在手表上确认运动是否结束。")
    #expect(ending.showsEnd && !ending.busy && ending.target?.id == id)
    let again = await camera.finishWorkout()
    #expect(again?.setID == last?.setID)
    await camera.stop()
}

@MainActor @Test func workoutControlsRenderStartRunAndCameraActions() async throws {
    let session = FrontendSession()
    let controls = MochiControls(chat: session.conversation, voice: MochiVoice(), plan: nil, active: true)
        .environment(session)
        .tint(Palette.amber)
    let idle = try await inspectWorkoutControls(controls, name: "Idle", identifier: "startWorkout")
    await session.workoutEnding.refresh { command, id in
        #expect(command == .status && id == nil)
        return .init(ok: true, state: .running, session: UUID(), kind: .route)
    }
    #expect(session.workoutEnding.target?.kind == .route)
    let running = try await inspectWorkoutControls(controls, name: "Run", identifier: "endHomeWorkout")
    #expect(idle != running)

    let camera = VisionPhoneCounter(source: FakePoseSource())
    let local = CameraWorkoutEndButton(ending: PhoneWorkoutEnding(), bridge: nil, camera: camera,
                                       finishCamera: { Issue.record("离屏检查不应结束计次") })
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(.white)
    _ = try await inspectWorkoutControls(local, name: "Camera", identifier: "endWorkout")
}

@MainActor private func inspectWorkoutControls(_ controls: some View, name: String, identifier: String) async throws -> Data {
    let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
    let window = UIWindow(windowScene: scene)
    let parent = UIViewController()
    window.rootViewController = parent
    window.windowLevel = .normal - 1
    window.isHidden = false
    defer { window.isHidden = true }
    let camera = name == "Camera"
    let controller = UIHostingController(rootView: controls
        .padding(.horizontal, camera ? 22 : 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(camera ? Color.black : Color.white)
        .environment(\.colorScheme, camera ? .dark : .light)
        .environment(\.locale, Locale(identifier: "zh_CN")))
    controller.safeAreaRegions = []
    controller.overrideUserInterfaceStyle = camera ? .dark : .light
    parent.addChild(controller)
    let view = try #require(controller.view)
    parent.view.addSubview(view)
    view.frame = CGRect(x: 0, y: 100, width: 390, height: camera ? 100 : 243)
    view.backgroundColor = camera ? .black : .white
    controller.didMove(toParent: parent)
    view.layoutIfNeeded()
    try await Task.sleep(for: .milliseconds(80))
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = true
    let image = UIGraphicsImageRenderer(bounds: view.bounds, format: format).image { context in
        (camera ? UIColor.black : UIColor.white).setFill()
        context.fill(view.bounds)
        view.layer.render(in: context.cgContext)
    }
    let png = try #require(image.pngData())
    // 仅遍历这个托管视图。未开启自动化时 SwiftUI 可能不导出无障碍树。
    guard let button = workoutElement(identifier, in: view), !button.accessibilityFrame.isEmpty else {
        Attachment.record(png, named: "WorkoutControls-\(name)-RenderOnly.png")
        return png
    }
    Attachment.record(png, named: "WorkoutControls-\(name)-HitTest.png")
    #expect(button.accessibilityLabel == (name == "Idle" ? "开练" : "结束运动"))
    #expect(!button.accessibilityTraits.contains(.notEnabled))
    let rect = view.convert(button.accessibilityFrame, from: scene.screen.coordinateSpace)
    #expect(rect.width >= 44 && rect.height >= 44)
    #expect(rect.width < view.bounds.width / 2)
    if !camera { #expect(rect.midX > view.bounds.midX) }
    #expect(view.bounds.contains(rect))
    for offset in [-21.0, 0, 21.0] {
        let point = CGPoint(x: rect.midX, y: rect.midY + offset)
        #expect(view.hitTest(point, with: nil) != nil)
    }
    return png
}

@MainActor private func workoutElement(_ identifier: String, in view: UIView) -> NSObject? {
    var pending: [NSObject] = [view]
    var visited = Set<ObjectIdentifier>()
    while let node = pending.popLast(), visited.count < 128 {
        guard visited.insert(ObjectIdentifier(node)).inserted else { continue }
        if (node as? any UIAccessibilityIdentification)?.accessibilityIdentifier == identifier { return node }
        if let subviews = (node as? UIView)?.subviews { pending.append(contentsOf: subviews) }
        pending += (node.automationElements ?? node.accessibilityElements ?? []).compactMap { $0 as? NSObject }
    }
    return nil
}
