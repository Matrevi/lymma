#if DEBUG
import Foundation
import TrainingCore

/// 仅用于调试预览、内置体验账号和 UI03，所有内容都在内存中。
actor JournalStub: PhoneJournal {
    private var saved: [SavedSet]
    private var failNext: Bool

    init(records: [SavedSet] = [], failFirstSave: Bool = true) {
        saved = records
        failNext = failFirstSave
    }

    func manualDraft(exerciseID: String) -> SetDraft {
        SetDraft(setID: UUID(), sessionID: nil, exerciseID: exerciseID,
                 exerciseVersion: 1, finishedAt: .now, detectedReps: 7)
    }

    func confirm(_ draft: SetDraft, reps: Int, expectedRevision: Int) throws(TrainingFailure) -> SavedSet {
        if failNext {
            failNext = false
            throw .saveFailed
        }
        let current = saved.first { $0.draft.setID == draft.setID }
        guard (current?.revision ?? 0) == expectedRevision else { throw .staleRevision }
        let result = SavedSet(draft: draft, confirmedReps: reps, revision: expectedRevision + 1, restUntil: nil)
        saved.removeAll { $0.draft.setID == draft.setID }
        saved.insert(result, at: 0)
        return result
    }

    func delete(setID: UUID, expectedRevision: Int) throws(TrainingFailure) {
        guard let index = saved.firstIndex(where: { $0.draft.setID == setID && $0.revision == expectedRevision })
        else { throw .staleRevision }
        saved.remove(at: index)
    }

    func sets(in interval: DateInterval) -> [SavedSet] {
        saved.filter { interval.contains($0.draft.finishedAt) }
    }
}
#endif
