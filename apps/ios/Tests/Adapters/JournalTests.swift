import Foundation
import Testing
import TrainingCore
@testable import LymmaPhone

@Test func persistsOnlyConfirmedSetsAndProtectsRevisions() async throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = LocalJournal(folder: folder)
    let draft = try await store.manualDraft(exerciseID: "bodyweight-squat")
    let interval = DateInterval(start: draft.finishedAt, duration: 10)
    let before = DateInterval(start: draft.finishedAt.addingTimeInterval(-10), duration: 10)
    #expect(try await store.sets(in: interval).isEmpty)
    let first = try await store.confirm(draft, reps: 8, expectedRevision: 0)
    #expect(try await store.confirm(draft, reps: 8, expectedRevision: 0) == first)
    #expect(try await store.sets(in: before).isEmpty)
    let reopened = LocalJournal(folder: folder)
    #expect(try await reopened.sets(in: interval) == [first])
    await #expect(throws: (any Error).self) {
        try await reopened.confirm(draft, reps: 7, expectedRevision: 0)
    }
    let edit = try await reopened.confirm(draft, reps: 9, expectedRevision: 1)
    #expect(edit.revision == 2)
    try await reopened.delete(setID: draft.setID, expectedRevision: 2)
    try await reopened.delete(setID: draft.setID, expectedRevision: 2)
    #expect(try await store.sets(in: interval).isEmpty)
    await #expect(throws: (any Error).self) {
        try await store.confirm(draft, reps: 8, expectedRevision: 3)
    }
}

@Test func refusesCorruptStore() async throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let file = folder.appending(path: "journal.json")
    let broken = Data("{".utf8)
    try broken.write(to: file)
    let store = LocalJournal(folder: folder)
    let draft = try await store.manualDraft(exerciseID: "bodyweight-squat")
    await #expect(throws: (any Error).self) {
        try await store.confirm(draft, reps: 8, expectedRevision: 0)
    }
    #expect(try Data(contentsOf: file) == broken)
}

@Test func computesRestDeadlineAndEnqueuesAtomicOutboxForLinkedSession() async throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }

    let finishedAt = Date(timeIntervalSince1970: 1_766_044_800) // 2026-12-18T08:00:00Z
    let confirmedAt = finishedAt.addingTimeInterval(9)
    let sessionID = UUID()

    let store = LocalJournal(
        folder: folder,
        restTargetSeconds: 60,
        now: { confirmedAt },
        sessionElapsedMs: { _ in 69_000 }
    )

    let draft = SetDraft(
        setID: UUID(),
        sessionID: sessionID,
        exerciseID: "single_arm_dumbbell_row",
        exerciseVersion: 1,
        finishedAt: finishedAt,
        detectedReps: 7
    )
    try await store.saveDraftCheckpoint(draft)
    #expect(try await store.pendingDrafts() == [draft])

    // 首次确认：改 7 为 8，计算剩余 51 秒休息，并在同一原子写入生成 1 条待发事件且清除草稿检查点
    let first = try await store.confirm(draft, reps: 8, expectedRevision: 0)
    #expect(first.confirmedReps == 8)
    #expect(first.restUntil == finishedAt.addingTimeInterval(60))
    #expect(first.restUntil?.timeIntervalSince(confirmedAt) == 51)
    #expect(try await store.pendingDrafts().isEmpty)

    // 相同提交重试：幂等返回原结果，不重复入队待发事件
    let replay = try await store.confirm(draft, reps: 8, expectedRevision: 0)
    #expect(replay == first)
    let pendingAfterFirst = try await store.pendingSyncEvents(for: sessionID)
    #expect(pendingAfterFirst.count == 1)
    #expect(pendingAfterFirst[0].kind == .setConfirmed)
    #expect(pendingAfterFirst[0].sequence == 1)
    #expect(pendingAfterFirst[0].confirmedReps == 8)

    // 改数不重启休息，且递增序号追加第二条待发事件
    let edited = try await store.confirm(draft, reps: 9, expectedRevision: 1)
    #expect(edited.revision == 2)
    #expect(edited.restUntil == nil)
    let pendingAfterEdit = try await store.pendingSyncEvents(for: sessionID)
    #expect(pendingAfterEdit.count == 2)
    #expect(pendingAfterEdit[1].sequence == 2)

    // 核销第一条回执，且其他会话 ID 不会误删
    try await store.acknowledgeSyncEvent(eventID: pendingAfterFirst[0].eventID, sessionID: UUID())
    #expect(try await store.pendingSyncEvents(for: sessionID).count == 2)
    try await store.acknowledgeSyncEvent(eventID: pendingAfterFirst[0].eventID, sessionID: sessionID)
    #expect(try await store.pendingSyncEvents(for: sessionID).count == 1)

    // 删除该组会原子追加 setDeleted 事件
    try await store.delete(setID: draft.setID, expectedRevision: 2)
    let pendingAfterDelete = try await store.pendingSyncEvents(for: sessionID)
    #expect(pendingAfterDelete.count == 2)
    #expect(pendingAfterDelete.last?.kind == .setDeleted)
    #expect(pendingAfterDelete.last?.revision == 3)
}

@Test func rejectsNewerMinWriterSchemaWithoutOverwriting() async throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let file = folder.appending(path: "journal.json")
    let future = Data(#"{"schema":1,"minWriterSchema":2,"sets":{},"deleted":{}}"#.utf8)
    try future.write(to: file)

    let store = LocalJournal(folder: folder)
    let draft = try await store.manualDraft(exerciseID: "bodyweight-squat")
    await #expect(throws: TrainingFailure.damagedStore) {
        try await store.confirm(draft, reps: 8, expectedRevision: 0)
    }
    #expect(try Data(contentsOf: file) == future)
}

@Test func persistsDurationAndDistanceActivityRecordsAndKeepsLegacyV1Compatible() async throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

    // 旧版仅含 {schema, sets, deleted} 的 v1 文件可零故障升级读写
    let file = folder.appending(path: "journal.json")
    try Data(#"{"schema":1,"sets":{},"deleted":{}}"#.utf8).write(to: file)

    let now = Date(timeIntervalSince1970: 1_766_044_800)
    let store = LocalJournal(folder: folder, now: { now })
    let interval = DateInterval(start: now.addingTimeInterval(-10), duration: 60)

    let plankID = UUID()
    let plank = try await store.recordDuration(id: plankID, exerciseID: "plank", durationSeconds: 120)
    #expect(plank.revision == 1)
    #expect(plank.durationSeconds == 120)
    // 相同提交幂等重放
    #expect(try await store.recordDuration(id: plankID, exerciseID: "plank", durationSeconds: 120, expectedRevision: 0) == plank)

    let run = try await store.recordDistance(exerciseID: "outdoor_running", distanceMeters: 5_000, durationSeconds: 1_650)
    #expect(run.revision == 1)
    #expect(run.distanceMeters == 5_000)

    // 计量口径不匹配拒绝写入
    await #expect(throws: TrainingFailure.invalidInput) {
        try await store.recordDuration(exerciseID: "bodyweight-squat", durationSeconds: 60)
    }
    await #expect(throws: TrainingFailure.invalidInput) {
        try await store.recordDistance(exerciseID: "plank", distanceMeters: 1_000)
    }

    // 重开后可恢复并导出成就样本
    let reopened = LocalJournal(folder: folder, now: { now })
    let records = try await reopened.activityRecords(in: interval)
    #expect(records.count == 2)
    let samples = try await reopened.achievementExerciseSamples()
    #expect(samples.contains { $0.exerciseID == "plank" && $0.durationSeconds == 120 })
    #expect(samples.contains { $0.exerciseID == "outdoor_running" && $0.distanceMeters == 5_000 })

    // 删除后保留删除标记，旧写不可复活
    try await reopened.deleteActivityRecord(id: plankID, expectedRevision: 1)
    try await reopened.deleteActivityRecord(id: plankID, expectedRevision: 1) // 幂等
    await #expect(throws: TrainingFailure.staleRevision) {
        try await reopened.recordDuration(id: plankID, exerciseID: "plank", durationSeconds: 180, expectedRevision: 2)
    }
}

@Test func persistsSetDetailLoadAndCleansUpOnSetDeletion() async throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }

    let store = LocalJournal(folder: folder)
    let draft = try await store.manualDraft(exerciseID: "dumbbell_bicep_curl")
    let saved = try await store.confirm(draft, reps: 8, expectedRevision: 0)

    let detail = SetDetailRecord(
        setID: saved.draft.setID,
        loadValue: 10,
        loadUnit: .lb,
        loadScope: .perHandSingleArm,
        workingSide: .right,
        rpe: 8,
        restSeconds: 60,
        evaluatedReps: 8,
        cleanReps: 7
    )
    try await store.saveSetDetail(detail)

    let reopened = LocalJournal(folder: folder)
    let loaded = try #require(try await reopened.setDetail(for: saved.draft.setID))
    #expect(loaded == detail)
    let volume = try #require(loaded.volumeKgReps(confirmedReps: saved.confirmedReps))
    #expect(abs(volume - 36.2873896) < 0.01)

    // 删除该组联动清除详情
    try await reopened.delete(setID: saved.draft.setID, expectedRevision: saved.revision)
    #expect(try await reopened.setDetail(for: saved.draft.setID) == nil)
}
