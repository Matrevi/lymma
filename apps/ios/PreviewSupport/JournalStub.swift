#if DEBUG
import Foundation
import TrainingCore

/// 仅用于预览和 UI03，所有内容都在内存中。
actor JournalStub: PhoneJournal {
    private var saved: SavedSet?
    private var failNext = true

    func manualDraft(exerciseID: String) -> SetDraft {
        SetDraft(setID: UUID(), sessionID: nil, exerciseID: exerciseID,
                 exerciseVersion: 1, finishedAt: .now, detectedReps: 7)
    }

    func confirm(_ draft: SetDraft, reps: Int, expectedRevision: Int) throws(TrainingFailure) -> SavedSet {
        if failNext {
            failNext = false
            throw .saveFailed
        }
        let result = SavedSet(draft: draft, confirmedReps: reps, revision: 1, restUntil: nil)
        saved = result
        return result
    }

    func delete(setID: UUID, expectedRevision: Int) { saved = nil }
    func sets(in interval: DateInterval) -> [SavedSet] { saved.map { [$0] } ?? [] }
}
#endif
