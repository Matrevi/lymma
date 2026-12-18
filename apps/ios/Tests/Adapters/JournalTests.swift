import Foundation
import Testing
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
