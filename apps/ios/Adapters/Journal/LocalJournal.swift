import Foundation
import TrainingCore

/// App 为每个日记目录持有唯一实例，所有读写在同一 actor 内连续完成。
actor LocalJournal: PhoneJournal {
    private struct Journal: Codable {
        let schema: Int
        var sets: [UUID: SavedSet]
        var deleted: [UUID: Int]
    }

    private let folder: URL
    private var file: URL { folder.appending(path: "journal.json") }

    init(folder: URL = URL.applicationSupportDirectory.appending(path: "Journal")) {
        self.folder = folder
    }

    func manualDraft(exerciseID: String) throws(TrainingFailure) -> SetDraft {
        guard exerciseID == "bodyweight-squat" else { throw .invalidInput }
        return SetDraft(setID: UUID(), sessionID: nil, exerciseID: exerciseID,
                        exerciseVersion: 1, finishedAt: .now, detectedReps: nil)
    }

    func confirm(_ draft: SetDraft, reps: Int, expectedRevision: Int) throws(TrainingFailure) -> SavedSet {
        guard Self.accepts(draft) else { throw .invalidInput }
        var journal = try read()
        let id = draft.setID
        let current = journal.sets[id]
        guard current == nil || current?.draft == draft else { throw .staleRevision }
        let request = JournalWrite(expected: expectedRevision, operation: .confirm(reps))
        guard let revision = try revision(in: journal, for: id, request: request) else {
            guard let current else { throw .staleRevision }
            return current
        }
        let result = SavedSet(draft: draft, confirmedReps: reps, revision: revision, restUntil: nil)
        journal.sets[id] = result
        try write(journal)
        return result
    }

    func delete(setID: UUID, expectedRevision: Int) throws(TrainingFailure) {
        var journal = try read()
        let request = JournalWrite(expected: expectedRevision, operation: .delete)
        guard let revision = try revision(in: journal, for: setID, request: request) else { return }
        journal.sets[setID] = nil
        journal.deleted[setID] = revision
        try write(journal)
    }

    func sets(in interval: DateInterval) throws(TrainingFailure) -> [SavedSet] {
        try read().sets.values.filter {
            interval.start <= $0.draft.finishedAt && $0.draft.finishedAt < interval.end
        }.sorted { $0.draft.finishedAt > $1.draft.finishedAt }
    }

    private func revision(in journal: Journal, for id: UUID,
                          request: JournalWrite) throws(TrainingFailure) -> Int? {
        let last = journal.sets[id].map {
            JournalWrite(expected: $0.revision - 1, operation: .confirm($0.confirmedReps))
        } ?? journal.deleted[id].map { JournalWrite(expected: $0 - 1, operation: .delete) }
        switch decideJournalWrite(last: last, request: request) {
        case .invalid: throw .invalidInput
        case .conflict: throw .staleRevision
        case .replay: return nil
        case .apply(let revision): return revision
        }
    }

    private static func accepts(_ draft: SetDraft) -> Bool {
        draft.exerciseID == "bodyweight-squat" && draft.exerciseVersion == 1 &&
        draft.sessionID == nil && draft.detectedReps == nil
    }

    private func read() throws(TrainingFailure) -> Journal {
        let data: Data
        do {
            data = try Data(contentsOf: file)
        } catch CocoaError.fileReadNoSuchFile {
            return Journal(schema: 1, sets: [:], deleted: [:])
        } catch {
            throw .unavailable
        }
        guard let value = try? JSONDecoder().decode(Journal.self, from: data),
              value.schema == 1,
              value.deleted.values.allSatisfy({ $0 > 1 }),
              value.sets.allSatisfy({ id, item in
                  id == item.draft.setID && value.deleted[id] == nil && item.revision > 0 &&
                  item.confirmedReps > 0 && item.restUntil == nil && Self.accepts(item.draft)
              }) else { throw .damagedStore }
        return value
    }

    private func write(_ journal: Journal) throws(TrainingFailure) {
        do {
            var directory = folder
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                attributes: [.protectionKey: FileProtectionType.complete])
            var attributes = URLResourceValues()
            attributes.isExcludedFromBackup = true
            try directory.setResourceValues(attributes)
            let data = try JSONEncoder().encode(journal)
            try data.write(to: file, options: [.atomic, .completeFileProtection])
        } catch {
            throw .saveFailed
        }
    }
}
