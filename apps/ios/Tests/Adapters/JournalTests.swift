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
    let draft = try await store.manualDraft(exerciseID: "bodyweight-squat")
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
