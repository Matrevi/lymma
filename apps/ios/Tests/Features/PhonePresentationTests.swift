import Foundation
import Testing
import TrainingCore
@testable import LymmaPhone

@Test func localizedWeekAndMonthUseConfirmedSets() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(secondsFromGMT: 8 * 3600))
    let friday = try #require(calendar.date(from: DateComponents(year: 2027, month: 1, day: 1)))
    let monday = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 28)))
    let week = TrainingDates.week(friday, calendar: calendar)
    #expect(week.start == monday)
    #expect(week.duration == 604800)
    func record(_ time: Date, reps: Int) -> SavedSet {
        let draft = SetDraft(setID: UUID(), sessionID: nil, exerciseID: "press",
                             exerciseVersion: 1, finishedAt: time, detectedReps: 7)
        return SavedSet(draft: draft, confirmedReps: reps, revision: 1, restUntil: nil)
    }
    let rows = [record(monday, reps: 5), record(friday, reps: 8), record(friday.addingTimeInterval(60), reps: 8),
                record(week.end, reps: 10), record(monday.addingTimeInterval(-1), reps: 3)]
    let total = TrainingSummary(rows, during: week, calendar: calendar)
    #expect(total.days == 2)
    #expect(total.groups == 3)
    #expect(total.reps == 21)
    let month = try #require(calendar.dateInterval(of: .month, for: friday))
    #expect(TrainingSummary(rows, during: month, calendar: calendar).reps == 26)
}

@Test func workoutMenuOffersOnlyTwoIndependentModes() {
    let modes = PhoneWorkoutMode.allCases
    #expect(modes.map(\.title) == ["开始训练", "开始跑步"])
    #expect(modes.map(\.watchKind) == [.strength, .running])
    #expect(modes.map(\.usesCamera) == [true, false])
    #expect(Set(Exercise.allCases.compactMap(\.cameraExerciseID)) == [
        "bodyweight-squat", "dumbbell_bicep_curl", "single_arm_dumbbell_row",
        "dumbbell_bench_press", "dumbbell_lateral_raise"
    ])
}

@MainActor @Test func workoutEndActionFollowsActiveSessionWithoutPausing() async throws {
    let session = FrontendSession()
    let ending = session.workoutEnding
    #expect(!ending.showsEnd)
    ending.requestedStart()
    #expect(ending.showsEnd && !session.requestWorkout(.training))
    var commands = [WatchLiveLink.Command]()
    let id = UUID()
    await ending.refresh(manual: true) { command, expected in
        commands.append(command)
        #expect(expected == nil)
        return .init(ok: true, state: .running, session: id, kind: .route)
    }
    let target = try #require(ending.target)
    #expect(ending.showsEnd && !ending.busy && !session.requestWorkout(.running))
    #expect(session.pendingWorkout == nil && commands == [.status])
    #expect(!FrontendSession().workoutEnding.showsEnd)

    // 暂停中的手表会话仍占用原位置，只有确认后才允许发送 end。
    let paused = WatchLiveLink.WatchStatus(ok: true, state: .paused, session: id, kind: .route)
    await ending.refresh { command, _ in commands.append(command); return paused }
    #expect(ending.showsEnd && ending.target == target && commands == [.status, .status])
    let accepted = await ending.finish(target) { command, expected in
        commands.append(command)
        #expect(ending.showsEnd && ending.busy && !session.requestWorkout(.training))
        if command == .status { return paused }
        #expect(command == .end && expected == id)
        return .init(ok: true, state: .finishing, session: id)
    }
    #expect(commands == [.status, .status, .status, .end])
    #expect(accepted && !ending.showsEnd && !ending.busy)
    #expect(session.requestWorkout(.training))
}

@MainActor @Test func workoutEndActionRecoversAfterUnconfirmedStartTimeout() async {
    let ending = PhoneWorkoutEnding()
    ending.requestedStart()
    #expect(ending.showsEnd)
    await ending.refresh(manual: true) { command, id in
        #expect(command == .status && id == nil)
        return nil
    }
    #expect(!ending.showsEnd && ending.notice != nil)
    let id = UUID()
    ending.receive(id: id, kind: .motion, ended: false)
    #expect(ending.showsEnd && ending.notice == nil)
    await ending.refresh(manual: true) { command, expected in
        #expect(command == .status && expected == nil)
        return nil
    }
    #expect(ending.showsEnd && ending.target?.id == id)
    ending.receive(id: id, kind: .motion, ended: true)
    #expect(!ending.showsEnd)
}

@MainActor @Test func endingWatchWorkoutChecksActiveSessionAndAcknowledgement() async throws {
    for phase in [WatchLiveLink.WatchStatus.State.running, .paused] {
        let ending = PhoneWorkoutEnding()
        let id = UUID()
        let status = WatchLiveLink.WatchStatus(ok: true, state: phase, session: id,
                                               kind: phase == .running ? .motion : .route)
        // 手机中途打开，未收到 lsStart 也能取回当前运动。
        await ending.refresh { _, _ in status }
        let active = try #require(ending.target)
        var commands = [WatchLiveLink.Command]()
        let accepted = await ending.finish(active) { command, session in
            commands.append(command)
            #expect(session == (command == .end ? id : nil))
            if command == .status {
                // 等待回执时迟到的同一场统计可能缺运动类型，不能把已核实的跑步改成力量。
                ending.receive(id: id, kind: .motion, ended: false)
                let duplicate = await ending.finish(active) { _, _ in Issue.record("重复发送"); return nil }
                #expect(!duplicate)
                return status
            }
            return .init(ok: true, state: .finishing, session: id)
        }
        #expect(accepted && commands == [.status, .end])
        #expect(ending.target == nil && ending.notice?.contains("已保存") != true)
        ending.receive(id: id, kind: active.kind, ended: false)
        #expect(ending.target == nil)
        let next = UUID()
        ending.receive(id: next, kind: .route, ended: false)
        ending.receive(id: id, kind: active.kind, ended: true)
        #expect(ending.target?.id == next)
    }
}

@MainActor @Test func endingWatchWorkoutNeverResendsOrAssumesSuccess() async throws {
    let id = UUID()
    let running = WatchLiveLink.WatchStatus(ok: true, state: .running, session: id, kind: .motion)
    let other = WatchLiveLink.WatchStatus(ok: true, state: .running, session: UUID(), kind: .motion)
    let responses: [WatchLiveLink.WatchStatus?] = [
        nil, other, .init(ok: false, state: .running, session: id),
        .init(ok: true, state: .idle), .init(ok: true, state: .starting, session: id),
        .init(ok: true, state: .finishing, session: UUID()), .init(ok: true, state: .summary, session: UUID())
    ]
    for response in responses {
        let ending = PhoneWorkoutEnding()
        ending.receive(id: id, kind: .motion, ended: false)
        let target = try #require(ending.target)
        var commands = [WatchLiveLink.Command]()
        let closed = await ending.finish(target) { command, _ in
            commands.append(command)
            return response
        }
        #expect(!closed && commands == [.status])
        #expect(ending.notice != nil && !ending.busy)
    }
    for response in [nil, running, other, .init(ok: false, state: .finishing, session: id)] {
        let ending = PhoneWorkoutEnding()
        ending.receive(id: id, kind: .motion, ended: false)
        let target = try #require(ending.target)
        var commands = [WatchLiveLink.Command]()
        let closed = await ending.finish(target) { command, _ in
            commands.append(command)
            return command == .status ? running : response
        }
        #expect(!closed && commands == (response == nil ? [.status, .end, .status] : [.status, .end]))
        #expect(ending.notice != nil && !ending.busy)
    }
}

@MainActor @Test func endingWatchWorkoutRecognizesIndependentCompletion() async throws {
    let id = UUID()
    for state in [WatchLiveLink.WatchStatus.State.finishing, .summary] {
        let ending = PhoneWorkoutEnding()
        ending.receive(id: id, kind: .motion, ended: false)
        let target = try #require(ending.target)
        let finished = await ending.finish(target) { command, _ in
            #expect(command == .status)
            return .init(ok: true, state: state, session: id)
        }
        #expect(finished && !ending.showsEnd && ending.notice == nil)
    }
    for arrivedDuring in [WatchLiveLink.Command.status, .end] {
        let ending = PhoneWorkoutEnding()
        ending.receive(id: id, kind: .motion, ended: false)
        let target = try #require(ending.target)
        let finished = await ending.finish(target) { command, _ in
            if command == arrivedDuring {
                ending.receive(id: id, kind: .motion, ended: true)
                return nil
            }
            #expect(command == .status && arrivedDuring == .end)
            return .init(ok: true, state: .running, session: id, kind: .motion)
        }
        #expect(finished && !ending.showsEnd && ending.notice == nil)
    }
}

@MainActor @Test func endingWatchWorkoutRecoversLostAcknowledgement() async throws {
    let ending = PhoneWorkoutEnding()
    let id = UUID()
    ending.receive(id: id, kind: .route, ended: false)
    let target = try #require(ending.target)
    var commands = [WatchLiveLink.Command]()
    let finished = await ending.finish(target) { command, session in
        commands.append(command)
        if command == .end {
            #expect(session == id)
            return nil
        }
        #expect(session == nil)
        return .init(ok: true, state: commands.count == 1 ? .running : .summary, session: id, kind: .route)
    }
    #expect(commands == [.status, .end, .status])
    #expect(finished && !ending.showsEnd && ending.notice == nil)
}

@MainActor @Test func endingWatchWorkoutOffersRetryOnlyForConfirmedRunningStatus() async {
    let id = UUID()
    let running = WatchLiveLink.WatchStatus(ok: true, state: .running, session: id, kind: .route)
    for responseIndex in [2, 3, 0] {
        let ending = PhoneWorkoutEnding()
        ending.receive(id: id, kind: .route, ended: false)
        var commands = [WatchLiveLink.Command]()
        let accepted = await ending.finish(ending.target) { command, _ in
            commands.append(command)
            return commands.count == 1 || commands.count == responseIndex ? running : nil
        }
        #expect(!accepted && ending.showsEnd && ending.target?.id == id)
        #expect(commands == (responseIndex == 2 ? [.status, .end] : [.status, .end, .status]))
        let expected = responseIndex == 0 ? "请在手表上确认运动是否结束。" : "手表还在记录运动。请再点一次结束。"
        #expect(ending.notice == expected)
    }
}

@MainActor @Test func endingWatchWorkoutAbandonsChangedConfirmation() async throws {
    let ending = PhoneWorkoutEnding()
    let id = UUID()
    let next = UUID()
    ending.receive(id: id, kind: .motion, ended: false)
    let target = try #require(ending.target)
    let closed = await ending.finish(target) { command, _ in
        #expect(command == .status)
        ending.receive(id: next, kind: .route, ended: false)
        return .init(ok: true, state: .running, session: id, kind: .motion)
    }
    #expect(!closed && ending.target?.id == next)
    let stale = await ending.finish(target) { _, _ in Issue.record("不应向新会话发送旧指令"); return nil }
    #expect(!stale && ending.target?.id == next)
}

@MainActor @Test func endingWatchWorkoutDoesNotRetargetWaitingRequest() async {
    let ending = PhoneWorkoutEnding()
    ending.requestedStart()
    let tapped = ending.target
    var stopped = false
    let next = UUID()
    let accepted = await ending.finish(tapped, stopCamera: { stopped = true }) { command, session in
        #expect(stopped && command == .status && session == nil)
        return .init(ok: true, state: .running, session: next, kind: .motion)
    }
    #expect(stopped && !accepted && ending.target?.id == next)
    #expect(ending.notice == "手机计次已停止。手表还在记录运动。请再点一次结束。")

    let waiting = PhoneWorkoutEnding()
    waiting.requestedStart()
    let unknown = await waiting.finish(waiting.target) { command, _ in
        #expect(command == .status)
        return nil
    }
    #expect(!unknown && !waiting.showsEnd && waiting.notice != nil)
    let local = PhoneWorkoutEnding()
    var stoppedLocally = false
    let done = await local.finish(nil, stopCamera: { stoppedLocally = true }) { _, _ in
        Issue.record("无手表时不发送请求")
        return nil
    }
    #expect(done && stoppedLocally && local.notice == nil)
}

@MainActor @Test func endingWatchWorkoutUsesStableSessionAcrossKindCorrection() async throws {
    let ending = PhoneWorkoutEnding()
    ending.requestedStart()
    let prompt = ending.confirmation
    let id = UUID()
    ending.receive(id: id, kind: .motion, ended: false)
    let selected = try #require(ending.confirmedTarget(for: prompt))
    var commands = [WatchLiveLink.Command]()
    let accepted = await ending.finish(selected) { command, session in
        commands.append(command)
        if command == .status { return .init(ok: true, state: .running, session: id, kind: .route) }
        #expect(session == id && ending.target?.kind == .route)
        return .init(ok: true, state: .finishing, session: id)
    }
    #expect(accepted && commands == [.status, .end] && !ending.showsEnd)
    ending.receive(id: UUID(), kind: .route, ended: false)
    #expect(ending.confirmedTarget(for: prompt) == nil)
}

@MainActor @Test func endingWatchWorkoutRecoversCurrentSessionAfterReplay() async throws {
    let ending = PhoneWorkoutEnding()
    let older = UUID(), current = UUID(), next = UUID()
    let status = WatchLiveLink.WatchStatus(ok: true, state: .running, session: current, kind: .route)
    await ending.refresh { _, _ in status }
    #expect(ending.receive(id: older, kind: .motion, ended: false))
    await ending.refresh { command, session in
        #expect(command == .status && session == nil)
        return status
    }
    #expect(ending.target?.id == current)
    #expect(!ending.receive(id: older, kind: .motion, ended: false))
    ending.receive(id: older, kind: .motion, ended: true)
    ending.receive(id: current, kind: .motion, ended: false)
    #expect(ending.target?.kind == .route)
    ending.receive(id: current, kind: .route, ended: false)
    await ending.refresh { _, _ in status }
    #expect(ending.target?.id == current)
    #expect(ending.receive(id: next, kind: .motion, ended: false))
    await ending.refresh { _, _ in .init(ok: true, state: .paused, session: next, kind: .motion) }
    #expect(ending.target?.id == next)
}
