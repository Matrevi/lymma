import Foundation
import Testing
import TrainingCore
@testable import LymmaPhone

/// 模拟旧版日记中没有自动计次读数的组，仍需通过生产确认与版本校验。
func historicalSetDraft(_ exerciseID: String, at time: Date = .now) -> SetDraft {
    SetDraft(setID: UUID(), sessionID: nil, exerciseID: exerciseID, exerciseVersion: 1,
             finishedAt: time, detectedReps: nil)
}

@Test func persistsOnlyConfirmedSetsAndProtectsRevisions() async throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = LocalJournal(folder: folder)
    let draft = historicalSetDraft("bodyweight-squat")
    let interval = DateInterval(start: draft.finishedAt, duration: 10)
    let before = DateInterval(start: draft.finishedAt.addingTimeInterval(-10), duration: 10)
    #expect(try await store.sets(in: interval).isEmpty)
    let first = try await store.confirm(draft, reps: 8, expectedRevision: 0)
    #expect(first.restUntil == nil)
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
    let draft = historicalSetDraft("bodyweight-squat")
    await #expect(throws: (any Error).self) {
        try await store.confirm(draft, reps: 8, expectedRevision: 0)
    }
    #expect(try Data(contentsOf: file) == broken)
}

@Test func linkedSetComputesFormalRestAndEditDoesNotRestartRest() async throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }

    let store = LocalJournal(folder: folder)
    let sessionID = UUID()
    let finishedAt = Date.now.addingTimeInterval(-9)

    await #expect(throws: TrainingFailure.invalidInput) {
        _ = try await store.linkedDraft(
            exerciseID: SupportedWatchCandidateExercise.dumbbell_bicep_curl.rawValue,
            sessionID: sessionID,
            detectedReps: 0,
            finishedAt: finishedAt
        )
    }

    let draft = try await store.linkedDraft(
        exerciseID: SupportedWatchCandidateExercise.dumbbell_bicep_curl.rawValue,
        sessionID: sessionID,
        detectedReps: 10,
        finishedAt: finishedAt
    )
    #expect(draft.sessionID == sessionID)
    #expect(draft.exerciseID == "dumbbell_bicep_curl")
    #expect(draft.detectedReps == 10)

    let first = try await store.confirm(draft, reps: 10, expectedRevision: 0)
    #expect(first.revision == 1)
    #expect(first.confirmedReps == 10)
    let restUntil = try #require(first.restUntil)
    let expectedDeadline = finishedAt.addingTimeInterval(60)
    #expect(abs(restUntil.timeIntervalSince(expectedDeadline)) < 0.001)
    let remaining = restUntil.timeIntervalSinceNow
    #expect(remaining > 45 && remaining <= 52)

    // 改数修订 1 -> 2 不得延长或重启正式休息截止时间。
    try await Task.sleep(for: .milliseconds(50))
    let edited = try await store.confirm(draft, reps: 12, expectedRevision: 1)
    #expect(edited.revision == 2)
    #expect(edited.confirmedReps == 12)
    #expect(edited.restUntil == restUntil)

    // 超过 60 秒的过期补录不启动正式休息。
    let expiredDraft = try await store.linkedDraft(
        exerciseID: SupportedWatchCandidateExercise.single_arm_dumbbell_row.rawValue,
        sessionID: sessionID,
        detectedReps: nil,
        finishedAt: Date.now.addingTimeInterval(-75)
    )
    let expiredSaved = try await store.confirm(expiredDraft, reps: 8, expectedRevision: 0)
    #expect(expiredSaved.restUntil == nil)

    // 重新打开磁盘日记后保留全部字段。
    let reopened = LocalJournal(folder: folder)
    let interval = DateInterval(start: finishedAt.addingTimeInterval(-5), duration: 30)
    let loaded = try await reopened.sets(in: interval)
    #expect(loaded == [edited])
    #expect(loaded.first?.draft.sessionID == sessionID)
    #expect(loaded.first?.draft.exerciseID == "dumbbell_bicep_curl")
    #expect(loaded.first?.draft.detectedReps == 10)
    #expect(loaded.first?.restUntil == restUntil)
}

@Test func rejectsUnlinkedRestUntilInCorruptStore() async throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let file = folder.appending(path: "journal.json")

    let setID = UUID()
    let finishedAt = Date(timeIntervalSince1970: 1_760_000_000)
    let corruptDraft = SetDraft(
        setID: setID,
        sessionID: nil,
        exerciseID: "bodyweight-squat",
        exerciseVersion: 1,
        finishedAt: finishedAt,
        detectedReps: nil
    )
    let corruptSet = SavedSet(
        draft: corruptDraft,
        confirmedReps: 8,
        revision: 1,
        restUntil: finishedAt.addingTimeInterval(60)
    )
    struct RawJournal: Codable {
        let schema: Int
        let sets: [UUID: SavedSet]
        let deleted: [UUID: Int]
    }
    let data = try JSONEncoder().encode(RawJournal(schema: 1, sets: [setID: corruptSet], deleted: [:]))
    try data.write(to: file)

    let store = LocalJournal(folder: folder)
    await #expect(throws: TrainingFailure.damagedStore) {
        _ = try await store.sets(in: DateInterval(start: .distantPast, end: .distantFuture))
    }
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
    #expect(edited.restUntil == first.restUntil)
    let pendingAfterEdit = try await store.pendingSyncEvents(for: sessionID)
    #expect(pendingAfterEdit.count == 2)
    #expect(pendingAfterEdit[1].sequence == 2)
    #expect(pendingAfterEdit[1].restUntilUTC == pendingAfterFirst[0].restUntilUTC)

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
    let draft = historicalSetDraft("bodyweight-squat")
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
    let draft = historicalSetDraft("dumbbell_bicep_curl")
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

@Test func concurrentConfirmationEditAndDeletionRemainIdempotentAfterReopen() async throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let journal = LocalJournal(folder: folder)
    let draft = try await journal.linkedDraft(exerciseID: "bodyweight-squat", sessionID: UUID(), detectedReps: 7)
    try await journal.saveDraftCheckpoint(draft)
    let other = SetDraft(setID: draft.setID, sessionID: nil, exerciseID: draft.exerciseID,
                         exerciseVersion: 1, finishedAt: draft.finishedAt, detectedReps: nil)
    await #expect(throws: TrainingFailure.staleRevision) { try await journal.saveDraftCheckpoint(other) }
    await #expect(throws: TrainingFailure.staleRevision) {
        _ = try await journal.confirm(other, reps: 8, expectedRevision: 0)
    }
    try await withThrowingTaskGroup(of: SavedSet.self) { group in
        for _ in 0..<20 {
            group.addTask { try await journal.confirm(draft, reps: 8, expectedRevision: 0) }
        }
        for try await result in group {
            #expect(result.revision == 1 && result.confirmedReps == 8)
        }
    }
    await #expect(throws: TrainingFailure.staleRevision) { try await journal.saveDraftCheckpoint(draft) }
    #expect(try await journal.pendingSyncEvents().count == 1)
    let reopened = LocalJournal(folder: folder)
    try await withThrowingTaskGroup(of: Bool.self) { group in
        for reps in [9, 10] {
            group.addTask {
                do {
                    _ = try await reopened.confirm(draft, reps: reps, expectedRevision: 1)
                    return true
                } catch TrainingFailure.staleRevision { return false }
            }
        }
        var wins = 0
        for try await result in group where result { wins += 1 }
        #expect(wins == 1)
    }
    for _ in 0..<2 { try await reopened.delete(setID: draft.setID, expectedRevision: 2) }
    await #expect(throws: TrainingFailure.staleRevision) {
        _ = try await reopened.confirm(draft, reps: 8, expectedRevision: 0)
    }
    #expect(try await reopened.pendingSyncEvents().map(\.revision) == [1, 2, 3])
    #expect(try await reopened.sets(in: DateInterval(start: .distantPast, end: .distantFuture)).isEmpty)
}

@Test func exhaustedJournalCountersLeaveOriginalFileUntouched() async throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let journal = LocalJournal(folder: folder)
    let session = UUID()
    let draft = try await journal.linkedDraft(exerciseID: "bodyweight-squat", sessionID: session, detectedReps: 7)
    _ = try await journal.confirm(draft, reps: 8, expectedRevision: 0)
    let file = folder.appending(path: "journal.json")
    let original = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
    for key in ["generation", "sessionSequences"] {
        var object = original
        if key == "generation" { object[key] = Int64.max }
        else { object[key] = [session.uuidString, Int64.max] as [Any] }
        let exhausted = try JSONSerialization.data(withJSONObject: object)
        try exhausted.write(to: file)
        await #expect(throws: TrainingFailure.damagedStore) {
            try await journal.delete(setID: draft.setID, expectedRevision: 1)
        }
        #expect(try Data(contentsOf: file) == exhausted)
    }
}

/// 直接生成旧版输入，避免用连续 N 次全量写入来准备数据。耗时仅作诊断，真机预算单独验收。
@Test func largeJournalSurvivesEditAndReopen() async throws {
    struct Fixture: Encodable {
        let schema = 1
        let sets: [UUID: SavedSet]
        let deleted: [UUID: Int] = [:]
    }
    let date = Date(timeIntervalSince1970: 1_700_000_000)
    let interval = DateInterval(start: date, duration: 60_000)
    for size in [100, 10_000, 50_000] {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "journal.json")
        var sets: [UUID: SavedSet] = [:]
        for index in 0..<size {
            let draft = SetDraft(setID: UUID(), sessionID: nil, exerciseID: "bodyweight-squat",
                                 exerciseVersion: 1, finishedAt: date.addingTimeInterval(Double(index)), detectedReps: nil)
            sets[draft.setID] = SavedSet(draft: draft, confirmedReps: 7, revision: 1, restUntil: nil)
        }
        let data = try JSONEncoder().encode(Fixture(sets: sets))
        try data.write(to: file)
        sets.removeAll()
        let journal = LocalJournal(folder: folder)
        let start = ContinuousClock.now
        let original = try await journal.sets(in: interval)
        let read = ContinuousClock.now
        try #require(original.count == size)
        let repeatRead = try await journal.sets(in: interval)
        let repeated = ContinuousClock.now
        try #require(repeatRead.count == size)
        let draft = original[size / 2].draft
        _ = try await journal.confirm(draft, reps: 8, expectedRevision: 1)
        let saved = ContinuousClock.now
        let recovered = try await LocalJournal(folder: folder).sets(in: interval)
        let reopened = ContinuousClock.now
        print("PRD03 count=\(size) bytes=\(data.count) cold=\(read-start) repeat=\(repeated-read) edit=\(saved-repeated) reopen=\(reopened-saved)")
        #expect(recovered.count == size)
        #expect(Set(recovered.map(\.draft.setID)) == Set(original.map(\.draft.setID)))
        #expect(recovered.filter { $0.revision == 2 && $0.confirmedReps == 8 }.map(\.draft.setID) == [draft.setID])
        #expect(recovered.filter { $0.revision == 1 && $0.confirmedReps == 7 }.count == size - 1)
    }
}

@Test func journalReuseRequiresIdenticalBytesAndReadableFile() async throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = folder.appending(path: "journal.json")
    let journal = LocalJournal(folder: folder)
    let draft = historicalSetDraft("bodyweight-squat")
    _ = try await journal.confirm(draft, reps: 7, expectedRevision: 0)
    let interval = DateInterval(start: .distantPast, end: .distantFuture)
    #expect(try await journal.sets(in: interval).first?.confirmedReps == 7)
    let original = try Data(contentsOf: file)
    let updated = Data(String(decoding: original, as: UTF8.self)
        .replacingOccurrences(of: #""confirmedReps":7"#, with: #""confirmedReps":8"#).utf8)
    try #require(updated.count == original.count && updated != original)
    try updated.write(to: file, options: .atomic)
    #expect(try await journal.sets(in: interval).first?.confirmedReps == 8)
    try Data(repeating: 0, count: original.count).write(to: file, options: .atomic)
    await #expect(throws: TrainingFailure.damagedStore) { _ = try await journal.sets(in: interval) }
    try FileManager.default.removeItem(at: file)
    #expect(try await journal.sets(in: interval).isEmpty)
}
