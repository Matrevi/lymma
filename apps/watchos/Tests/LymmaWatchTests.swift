import Foundation
import MotionKit
import SwiftUI
import Testing
@testable import LymmaWatch

/// 支持的模式还包括仅可从深链启动的自由运动。
@Test func workoutModesAreStrengthRunAndFree() {
    #expect(WorkoutMode.all.map(\.id) == ["strength", "run", "free"])
}

/// 旧版 iPhone 仍可能发来步行或功能训练的启动请求，名称要映射到现有入口。
@Test func retiredActivitiesKeepTheirTitles() {
    #expect(WorkoutMode.title(for: .walking) == "跑步")
    #expect(WorkoutMode.title(for: .functionalStrengthTraining) == "力量训练")
}

/// 跑步目标距离通过 LiveLink 的 application context 传到手表。
@Test func runTargetContextRoundTrips() {
    let context = LiveLink.runTargetContext(meters: 5000)
    #expect(LiveLink.parseRunTarget(context) == 5000)
    #expect(LiveLink.parseRunTarget([:]) == nil)
    #expect(LiveLink.parseRunTarget([LiveLink.runTargetKey: -1.0]) == 0)
}

/// 深色小马冷启动动画：柔颈探头期间 L 底座保持稳固、2.89 s 定格态完整展开且静止顶点与官方 SVG 零偏差。
@Test func ponyLaunchTimelineGroundsBaseAndCompletesByClimax() {
    // 1. 静止无变形时，顶点严格等于官方 SVG 坐标。
    let restEarTip = LymmaLaunchTimeline.deformPonyPoint(672, 173, rig: .neutral)
    #expect(abs(restEarTip.x - 672) < 0.0001)
    #expect(abs(restEarTip.y - 173) < 0.0001)

    // 2. 左探（0.55 s）与右探（1.18 s 眨眼瞬间）：头部转向明显，但 L 底座（y >= 845）不发生旋转漂移。
    let leftPeek = LymmaLaunchTimeline.sample(at: 0.55)
    #expect(leftPeek.rig.headAngleDeg < -10.0)
    #expect(leftPeek.scarfVisible == false)
    let groundedFoot = LymmaLaunchTimeline.deformPonyPoint(453, 1049, rig: LymmaLaunchFrameState.Rig(
        headAngleDeg: leftPeek.rig.headAngleDeg,
        headShiftX: leftPeek.rig.headShiftX,
        headArcY: leftPeek.rig.headArcY,
        earLagDeg: leftPeek.rig.earLagDeg,
        earPerkDeg: leftPeek.rig.earPerkDeg,
        squashY: 1.0
    ))
    #expect(abs(groundedFoot.x - 453) < 0.0001)
    #expect(abs(groundedFoot.y - 1049) < 0.0001)

    let rightBlink = LymmaLaunchTimeline.sample(at: 1.18)
    #expect(rightBlink.rig.headAngleDeg > 8.0)
    #expect(rightBlink.eyeScaleY < 0.15)

    // 3. 2.89 s 完整定格态：围巾 100% 展开、居中归位、全部 5 个字标字母可见。
    let climax = LymmaLaunchTimeline.sample(at: 2.89)
    #expect(climax.ponyAlpha == 1.0)
    #expect(abs(climax.centerShiftX) < 0.0001)
    #expect(climax.scarfVisible == true)
    #expect(climax.scarfTailProgress == 1.0)
    #expect(climax.wordmarkLetters.count == 5)
    #expect(climax.wordmarkLetters.allSatisfy { $0.opacity > 0.99 && abs($0.offsetY) < 0.01 })
}

/// 暂停期间休息计时冻结且恢复后继续累计；手动结组通过水位线去重，延迟算法切组绝不重复入组；手动结束休息后新计次归属下一组。
@Test func restTrackerFreezesDuringPauseAndDeduplicatesManualClose() {
    let t0 = Date(timeIntervalSince1970: 1_735_000_000)
    var tracker = WorkoutRestTracker(mode: .standard)

    var s1 = LiveSnapshot()
    s1.inSet = true
    s1.repCount = 8
    s1.repsInSet = 8
    s1.activity = 0.25
    let u1 = tracker.ingest(snapshot: s1, at: t0)
    #expect(u1 == .none)
    #expect(tracker.displayedRepsInSet == 8)
    #expect(tracker.completedSetsCount == 0)
    #expect(tracker.isInRest == false)
    #expect(tracker.restElapsed(at: t0) == 0)

    // 手动完成第 1 组：立刻记入 8 次并开始休息
    let manual = tracker.completeCurrentSetManually(at: t0.addingTimeInterval(1))
    #expect(manual.completedSet?.number == 1)
    #expect(manual.completedSet?.reps == 8)
    #expect(manual.finalizedSetReps == 8)
    #expect(tracker.completedSetsCount == 1)
    #expect(tracker.displayedRepsInSet == 0)
    #expect(tracker.closedRepCountWatermark == 8)
    #expect(tracker.isInRest == true)
    #expect(tracker.restStartDate == t0.addingTimeInterval(1))

    // 2.5 秒后 LiveMotionAnalyzer 补发同一组结束事件，水位线去重后完全忽略且不重置休息起点
    var delayedEnd = LiveSnapshot()
    delayedEnd.inSet = false
    delayedEnd.repCount = 8
    delayedEnd.setCount = 1
    delayedEnd.lastSetReps = 8
    delayedEnd.restSeconds = 2.5
    let dedup = tracker.ingest(snapshot: delayedEnd, at: t0.addingTimeInterval(3.5))
    #expect(dedup == .none)
    #expect(tracker.completedSetsCount == 1)
    #expect(tracker.restStartDate == t0.addingTimeInterval(1))
    #expect(abs(tracker.restElapsed(at: t0.addingTimeInterval(3.5)) - 2.5) < 0.0001)

    // 休息满 10 秒时进入暂停，暂停 30 秒期间计时完全冻结在 10 秒
    tracker.setPaused(true, at: t0.addingTimeInterval(11))
    #expect(abs(tracker.restElapsed(at: t0.addingTimeInterval(11)) - 10) < 0.0001)
    #expect(abs(tracker.restElapsed(at: t0.addingTimeInterval(41)) - 10) < 0.0001)

    // 恢复训练 5 秒后平滑续计到 15 秒
    tracker.setPaused(false, at: t0.addingTimeInterval(41))
    #expect(abs(tracker.restElapsed(at: t0.addingTimeInterval(46)) - 15) < 0.0001)

    // 手动结束休息：清零休息态，随后新计次归属第 2 组
    tracker.endRestManually()
    #expect(tracker.isInRest == false)
    #expect(tracker.restStartDate == nil)
    #expect(tracker.restElapsed(at: t0.addingTimeInterval(50)) == 0)

    var s2 = LiveSnapshot()
    s2.inSet = true
    s2.setCount = 1
    s2.repCount = 11
    s2.repsInSet = 3
    s2.activity = 0.22
    let u2 = tracker.ingest(snapshot: s2, at: t0.addingTimeInterval(52))
    #expect(u2 == .none)
    #expect(tracker.displayedRepsInSet == 3)
    #expect(tracker.completedSetsCount == 1)

    // 训练中途收尾：未结组的 3 次被计入第 2 组且不会二次计组
    let finalReps = tracker.finish()
    #expect(finalReps == 3)
    #expect(tracker.completedSetsCount == 2)
    #expect(tracker.displayedRepsInSet == 0)
    #expect(tracker.isInRest == false)
    #expect(tracker.finish() == nil)
}

/// 灵敏模式在 1.8 秒低强度或 4.5 秒无新计次时提前切组且同样防重（且恢复暂停不误超时）；仅手动模式完全屏蔽自动切组。
@Test func restTrackerSensitiveAndManualOnlyModesBehaveDeterministically() {
    let t0 = Date(timeIntervalSince1970: 1_735_001_000)

    // 1. 灵敏模式：低强度 1.8 s 提前切入休息并回溯休息起点，同时水位线屏蔽算法补发切组
    var sensitive = WorkoutRestTracker(mode: .sensitive)
    var repSnap = LiveSnapshot()
    repSnap.inSet = true
    repSnap.repCount = 6
    repSnap.repsInSet = 6
    repSnap.activity = 0.20
    #expect(sensitive.ingest(snapshot: repSnap, at: t0) == .none)

    var quietSnap = repSnap
    quietSnap.activity = 0.02
    #expect(sensitive.ingest(snapshot: quietSnap, at: t0.addingTimeInterval(1.0)) == .none)
    #expect(sensitive.ingest(snapshot: quietSnap, at: t0.addingTimeInterval(2.7)) == .none)

    let earlyQuiet = sensitive.ingest(snapshot: quietSnap, at: t0.addingTimeInterval(2.8))
    #expect(earlyQuiet.completedSet?.number == 1)
    #expect(earlyQuiet.completedSet?.reps == 6)
    #expect(earlyQuiet.finalizedSetReps == 6)
    #expect(sensitive.completedSetsCount == 1)
    #expect(sensitive.isInRest == true)
    #expect(sensitive.restStartDate == t0.addingTimeInterval(1.0))
    #expect(abs(sensitive.restElapsed(at: t0.addingTimeInterval(2.8)) - 1.8) < 0.0001)

    var delayedAnalyzer = quietSnap
    delayedAnalyzer.inSet = false
    delayedAnalyzer.setCount = 1
    delayedAnalyzer.lastSetReps = 6
    delayedAnalyzer.repsInSet = 0
    delayedAnalyzer.restSeconds = 2.5
    #expect(sensitive.ingest(snapshot: delayedAnalyzer, at: t0.addingTimeInterval(3.5)) == .none)
    #expect(sensitive.completedSetsCount == 1)
    #expect(sensitive.restStartDate == t0.addingTimeInterval(1.0))

    // 2. 灵敏模式：新组首次计次自动退出休息；暂停 20 秒恢复后不立即触发 4.5 秒无动作超时，满 4.5 秒后再切组
    var nextSetSnap = LiveSnapshot()
    nextSetSnap.inSet = true
    nextSetSnap.setCount = 1
    nextSetSnap.repCount = 7
    nextSetSnap.repsInSet = 1
    nextSetSnap.activity = 0.18
    #expect(sensitive.ingest(snapshot: nextSetSnap, at: t0.addingTimeInterval(10.0)) == .none)
    #expect(sensitive.isInRest == false)
    #expect(sensitive.displayedRepsInSet == 1)

    sensitive.setPaused(true, at: t0.addingTimeInterval(11.0))
    sensitive.setPaused(false, at: t0.addingTimeInterval(31.0))

    var moderateNoRep = nextSetSnap
    moderateNoRep.activity = 0.09
    #expect(sensitive.ingest(snapshot: moderateNoRep, at: t0.addingTimeInterval(32.0)) == .none)
    #expect(sensitive.ingest(snapshot: moderateNoRep, at: t0.addingTimeInterval(35.4)) == .none)

    let noRepClose = sensitive.ingest(snapshot: moderateNoRep, at: t0.addingTimeInterval(35.5))
    #expect(noRepClose.completedSet?.number == 2)
    #expect(noRepClose.completedSet?.reps == 1)
    #expect(noRepClose.finalizedSetReps == 1)
    #expect(sensitive.completedSetsCount == 2)
    #expect(sensitive.restStartDate == t0.addingTimeInterval(31.0))

    // 3. 仅手动模式：屏蔽算法自动切组与静音超时，仅响应手动「完成本组」与新动作计次退出休息
    var manual = WorkoutRestTracker(mode: .manualOnly)
    var m1 = LiveSnapshot()
    m1.inSet = true
    m1.repCount = 5
    m1.repsInSet = 5
    m1.activity = 0.25
    #expect(manual.ingest(snapshot: m1, at: t0) == .none)

    var mAutoEnd = m1
    mAutoEnd.inSet = false
    mAutoEnd.setCount = 1
    mAutoEnd.lastSetReps = 5
    mAutoEnd.repsInSet = 0
    mAutoEnd.restSeconds = 2.5
    mAutoEnd.activity = 0.01
    #expect(manual.ingest(snapshot: mAutoEnd, at: t0.addingTimeInterval(3.0)) == .none)
    #expect(manual.ingest(snapshot: mAutoEnd, at: t0.addingTimeInterval(12.0)) == .none)
    #expect(manual.isInRest == false)
    #expect(manual.completedSetsCount == 0)
    #expect(manual.displayedRepsInSet == 5)

    let closed = manual.completeCurrentSetManually(at: t0.addingTimeInterval(14.0))
    #expect(closed.completedSet?.number == 1)
    #expect(closed.completedSet?.reps == 5)
    #expect(manual.isInRest == true)
    #expect(manual.completedSetsCount == 1)

    var mNextRep = mAutoEnd
    mNextRep.inSet = true
    mNextRep.repCount = 6
    mNextRep.repsInSet = 1
    mNextRep.activity = 0.20
    #expect(manual.ingest(snapshot: mNextRep, at: t0.addingTimeInterval(20.0)) == .none)
    #expect(manual.isInRest == false)
    #expect(manual.displayedRepsInSet == 1)

    // 4. 暂停隔离回归：暂停期间收到的快照既不能清空已冻结的休息计时，也不能吞掉 setCount 边沿。
    var pauseGuard = WorkoutRestTracker(mode: .standard)
    var pRep = LiveSnapshot()
    pRep.inSet = true
    pRep.repCount = 4
    pRep.repsInSet = 4
    #expect(pauseGuard.ingest(snapshot: pRep, at: t0) == .none)
    pauseGuard.setPaused(true, at: t0.addingTimeInterval(1.0))

    // 暂停中若误收到 setCount 递增，不得提前吞掉边沿。
    var pausedEdge = pRep
    pausedEdge.setCount = 1
    pausedEdge.inSet = false
    pausedEdge.repsInSet = 0
    pausedEdge.restSeconds = 2.5
    #expect(pauseGuard.ingest(snapshot: pausedEdge, at: t0.addingTimeInterval(4.0)) == .none)
    #expect(pauseGuard.completedSetsCount == 0)

    // 恢复后再收到该 setCount=1，仍可正常结组进入休息。
    pauseGuard.setPaused(false, at: t0.addingTimeInterval(10.0))
    pausedEdge.restSeconds = 0.0
    let resumedClose = pauseGuard.ingest(snapshot: pausedEdge, at: t0.addingTimeInterval(10.5))
    #expect(resumedClose.completedSet?.number == 1)
    #expect(resumedClose.completedSet?.reps == 4)
    #expect(pauseGuard.isInRest == true)

    // 休息中再次暂停并收到误计次快照：不得清空冻结中的休息计时。
    pauseGuard.setPaused(true, at: t0.addingTimeInterval(15.5))
    var ghostRep = pausedEdge
    ghostRep.inSet = true
    ghostRep.repCount = 5
    ghostRep.repsInSet = 1
    #expect(pauseGuard.ingest(snapshot: ghostRep, at: t0.addingTimeInterval(20.0)) == .none)
    #expect(pauseGuard.isInRest == true)
    #expect(abs(pauseGuard.restElapsed(at: t0.addingTimeInterval(25.0)) - 5.0) < 0.0001)
}

/// 本地历史存储支持力量/跑步往返还原、20 条上限截断、单条删除以及损坏文件只报错不覆写保护。
@Test func workoutHistoryStorePersistsCapsDeletesAndProtectsCorruptFile() throws {
    let tempFolder = FileManager.default.temporaryDirectory
        .appendingPathComponent("lymma-watch-history-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: tempFolder) }

    let store = WorkoutHistoryStore(folder: tempFolder)
    #expect(try store.load().isEmpty)

    let baseDate = Date(timeIntervalSince1970: 1_735_010_000)
    let strengthRecap = WorkoutRecap(
        kind: .motion,
        title: "力量训练",
        duration: 1840,
        setReps: [12, 10, 8],
        totalReps: 30,
        distanceMeters: 0,
        splitPaces: [],
        averagePace: 0,
        averageHeartRate: 132.5,
        heartSeries: [110, 128, 145, 138],
        targetMeters: nil,
        goalReached: false
    )
    let runRecap = WorkoutRecap(
        kind: .route,
        title: "跑步",
        duration: 1620,
        setReps: [],
        totalReps: 0,
        distanceMeters: 5020,
        splitPaces: [330, 322, 318, 325, 315],
        averagePace: 322.7,
        averageHeartRate: 158.0,
        heartSeries: [142, 155, 164, 168],
        targetMeters: 5000,
        goalReached: true
    )

    let strengthItem = WatchWorkoutHistoryItem(id: UUID(), finishedAt: baseDate, recap: strengthRecap)
    let runItem = WatchWorkoutHistoryItem(id: UUID(), finishedAt: baseDate.addingTimeInterval(3600), recap: runRecap)

    try store.append(strengthItem)
    try store.append(runItem)

    // 模拟冷重启后重新加载：顺序为最新在前，WorkoutRecap 完整等价还原，且排除 iCloud 备份
    let reopened = WorkoutHistoryStore(folder: tempFolder)
    let loaded = try reopened.load()
    #expect(loaded.count == 2)
    #expect(loaded[0].id == runItem.id)
    #expect(loaded[0].recap == runRecap)
    #expect(loaded[1].id == strengthItem.id)
    #expect(loaded[1].recap == strengthRecap)
    #expect((try reopened.fileURL.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup) == true)
    #expect((try reopened.folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup) == true)

    // 写入超过 20 条：自动截断只保留最新 20 条，且同 ID 去重不重复入库
    var extraIDs: [UUID] = []
    for index in 1...23 {
        let id = UUID()
        extraIDs.append(id)
        let recap = WorkoutRecap(
            kind: .motion,
            title: "力量训练 #\(index)",
            duration: Double(600 + index),
            setReps: [10, index],
            totalReps: 10 + index
        )
        let item = WatchWorkoutHistoryItem(
            id: id,
            finishedAt: baseDate.addingTimeInterval(Double(7200 + index * 60)),
            recap: recap
        )
        try reopened.append(item)
    }

    let capped = try reopened.load()
    #expect(capped.count == WorkoutHistoryStore.maxItems)
    #expect(capped.first?.id == extraIDs.last)
    #expect(capped.last?.id == extraIDs[3])

    // 删除单条生效并持久化
    let deleteTarget = extraIDs[10]
    let afterDelete = try reopened.delete(id: deleteTarget)
    #expect(afterDelete.count == WorkoutHistoryStore.maxItems - 1)
    #expect(!afterDelete.contains { $0.id == deleteTarget })
    #expect(try WorkoutHistoryStore(folder: tempFolder).load().count == WorkoutHistoryStore.maxItems - 1)

    // 写入损坏字节：load / append 均抛出 .damagedStore 且原损坏字节完好保留
    let corruptBytes = Data("{corrupt-history-payload".utf8)
    try corruptBytes.write(to: reopened.fileURL, options: .atomic)

    #expect(throws: HistoryStoreError.damagedStore) {
        _ = try reopened.load()
    }
    #expect(throws: HistoryStoreError.damagedStore) {
        _ = try reopened.append(strengthItem)
    }
    #expect(try Data(contentsOf: reopened.fileURL) == corruptBytes)

    // 不支持的 schema 版本同样判为 .damagedStore 且保留原字节
    let unknownSchemaBytes = Data(#"{"schema":99,"items":[]}"#.utf8)
    try unknownSchemaBytes.write(to: reopened.fileURL, options: .atomic)
    #expect(throws: HistoryStoreError.damagedStore) {
        _ = try reopened.load()
    }
    #expect(try Data(contentsOf: reopened.fileURL) == unknownSchemaBytes)

    // 用户显式清空损坏历史后恢复干净空库
    try reopened.resetDamagedStore()
    #expect(try reopened.load().isEmpty)
    let recovered = try reopened.append(strengthItem)
    #expect(recovered.count == 1)
    #expect(recovered[0].recap == strengthRecap)
}

/// 开始页只有力量训练和跑步两个按钮；自由运动的定义保留（深链仍可用），但开始页不给入口。
@MainActor @Test func startPageShowsOnlyStrengthAndRun() {
    #expect(StartView.visibleModes.map(\.id) == ["strength", "run"])
    #expect(WorkoutMode.all.map(\.id).contains("free"))
}

/// 居中并贴合：放得下不缩；放不下等比缩小到刚好；缩到下限还放不下才改为滚动。
@MainActor @Test func fitCenterPlansScaleAndScroll() {
    let fits = FitCenter<EmptyView>.plan(contentHeight: 140, available: 172, minScale: 0.72)
    #expect(fits.scale == 1 && !fits.scrolls)

    let shrink = FitCenter<EmptyView>.plan(contentHeight: 200, available: 160, minScale: 0.72)
    #expect(abs(shrink.scale - 0.8) < 0.0001 && !shrink.scrolls)

    let tooTall = FitCenter<EmptyView>.plan(contentHeight: 300, available: 160, minScale: 0.72)
    #expect(tooTall.scrolls)

    // 还没量出内容高度（第一帧）时不缩放、不滚动
    let unmeasured = FitCenter<EmptyView>.plan(contentHeight: 0, available: 160, minScale: 0.72)
    #expect(unmeasured.scale == 1 && !unmeasured.scrolls)
}

/// 休息倒计时：剩余、超时、提醒线与目标时长的限制。
@Test func restCountdownRemainingAndOvertime() {
    let start = RestCountdown(elapsed: 0, target: 60)
    #expect(start.remaining == 60 && !start.reached && start.progress == 1)

    let mid = RestCountdown(elapsed: 23, target: 60)
    #expect(mid.remaining == 37 && !mid.isOvertime && !mid.isWarning)

    let warn = RestCountdown(elapsed: 52, target: 60)
    #expect(warn.remaining == 8 && warn.isWarning && !warn.reached)

    let exact = RestCountdown(elapsed: 60, target: 60)
    #expect(exact.remaining == 0 && exact.reached && !exact.isOvertime)

    let over = RestCountdown(elapsed: 72, target: 60)
    #expect(over.remaining == 0 && over.overtime == 12 && over.isOvertime)

    // 异常输入不出现负数
    let weird = RestCountdown(elapsed: -5, target: nil)
    #expect(weird.remaining == 60 && weird.overtime == 0)
    #expect(RestCountdown(elapsed: .nan, target: 60).remaining == 60)
}

@Test func restTargetIsSanitized() {
    #expect(RestCountdown.sanitizedTarget(nil) == 60)
    #expect(RestCountdown.sanitizedTarget(0) == 60)
    #expect(RestCountdown.sanitizedTarget(-30) == 60)
    #expect(RestCountdown.sanitizedTarget(.nan) == 60)
    #expect(RestCountdown.sanitizedTarget(5) == 10)
    #expect(RestCountdown.sanitizedTarget(1000) == 600)
    #expect(RestCountdown.sanitizedTarget(90) == 90)
}

/// 准备画面文案：轮换三句；暂停固定一句；不做动画时固定第一句；下标越界、负数都安全。
@Test func readyCopyRotatesAndFallsBack() {
    #expect(ReadyCopy.rotation.count == 3)
    #expect(ReadyCopy.lines(index: 0, paused: false, animated: true) == ["准备好了", "就开练吧～"])
    #expect(ReadyCopy.lines(index: 1, paused: false, animated: true) == ["深呼吸", "肩膀放松～"])
    #expect(ReadyCopy.lines(index: 3, paused: false, animated: true) == ReadyCopy.rotation[0])
    #expect(ReadyCopy.lines(index: -1, paused: false, animated: true) == ReadyCopy.rotation[2])
    #expect(ReadyCopy.lines(index: 2, paused: false, animated: false) == ReadyCopy.rotation[0])
    #expect(ReadyCopy.lines(index: 2, paused: true, animated: true) == ["先歇一会儿", "准备好再来～"])
}

/// 屏幕边缘倒计时线：路径从上方正中起笔，剩余的一段永远是 [1 - 剩余, 1]；剩余为 0 不画。
@Test func perimeterLineSegment() {
    let full = ScreenPerimeterLine.segment(progress: 1)
    #expect(full?.from == 0 && full?.to == 1)
    #expect(ScreenPerimeterLine.segment(progress: 0) == nil)
    #expect(ScreenPerimeterLine.segment(progress: -3) == nil)
    let half = ScreenPerimeterLine.segment(progress: 0.5)
    #expect(half?.from == 0.5 && half?.to == 1)
    #expect(ScreenPerimeterLine.segment(progress: 7)?.from == 0)   // 超过 1 按满圈
}

/// 圆角路径起点在上方正中，且完全落在给定矩形里（真机上不会伸出屏幕）。
@Test func perimeterPathStaysInsideRect() {
    let rect = CGRect(x: 0, y: 0, width: 208, height: 248)
    let path = PerimeterPath(cornerRadius: 60).path(in: rect)
    #expect(rect.insetBy(dx: -0.001, dy: -0.001).contains(path.boundingRect))
    #expect(path.currentPoint != nil)
    // 起点：上方正中
    var first: CGPoint?
    path.forEach { el in if first == nil, case .move(let pt) = el { first = pt } }
    #expect(first == CGPoint(x: 104, y: 0))
}

@Test func finalizationRequiresCurrentSessionAndReportsIndependentSaveResults() {
    let first = NSObject(), second = NSObject()
    var gate = WorkoutFinishGate()
    let stale = gate.begin(callback: first, current: second)
    #expect(!stale)
    let initial = gate.begin(callback: first, current: first)
    #expect(initial)
    let repeated = gate.begin(callback: first, current: first)
    #expect(!repeated)
    let absent = gate.begin(callback: first, current: nil)
    #expect(!absent)
    let newSession = gate.begin(callback: second, current: second)
    #expect(newSession)
    let unstaged = WorkoutSaveResult(healthConfirmed: true, historySaved: true, transferStaged: false)
    #expect(!unstaged.complete && unstaged.message.contains("同步文件未就绪"))
    for health in [true, false] {
        for history in [true, false] {
            let result = WorkoutSaveResult(healthConfirmed: health, historySaved: history)
            #expect(result.complete == (health && history))
            #expect(result.message.contains("已存到 Apple 健康") == health)
            #expect(result.message.contains("手表历史未保存") == !history)
            #expect(result.message.contains("请先核对") == !health)
        }
    }
}

@Test func watchOutboxKeepsOriginalUntilBothFilesAreReady() throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let start = Date(timeIntervalSince1970: 1_700_000_000)
    let meta = SessionMeta(startDate: start, endDate: start.addingTimeInterval(1),
                           sampleRate: 15, sampleCount: 1, activityName: "合成记录")
    let base = folder.appending(path: meta.id.uuidString)
    let sidecar = base.appendingPathExtension("json")
    let target = base.appendingPathExtension("lsms")
    let raw = base.appendingPathExtension("raw")
    let manager = FileManager.default
    let data = Data([1, 2, 3])
    try manager.createDirectory(at: folder, withIntermediateDirectories: true)
    try data.write(to: raw)
    for conflict in [sidecar, target] {
        try manager.createDirectory(at: conflict, withIntermediateDirectories: false)
        #expect(throws: (any Error).self) {
            try WatchTransferFiles.stage(data, meta: meta, in: folder)
        }
        #expect(try Data(contentsOf: raw) == data)
        try manager.removeItem(at: conflict)
    }
    let url = try WatchTransferFiles.stage(data, meta: meta, in: folder)
    #expect(try Data(contentsOf: url) == data)
    #expect(!manager.fileExists(atPath: raw.path))
    let saved = try JSONDecoder.lucky.decode(SessionMeta.self, from: Data(contentsOf: sidecar))
    #expect(saved == meta)
    for item in [folder, url, sidecar] {
        #expect(try item.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }
}

@Test func pausedMotionIsExcludedBeforeRecordingAndLateBatchesStayExcluded() {
    var window = WorkoutCaptureWindow()
    func take(_ t: TimeInterval) -> Bool { window.accept(t) }
    #expect(take(2))
    #expect(!take(.nan))
    window.setPaused(true, at: 3)
    #expect(!take(4))
    window.setPaused(false, at: 6)
    #expect(!take(5.9))
    #expect(take(6))
    #expect(!take(6))
    #expect(!take(5))
    #expect(take(7))
    window = WorkoutCaptureWindow()
    #expect(take(1))
}
