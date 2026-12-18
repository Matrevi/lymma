import Foundation
import TrainingCore

struct SetDraft: Sendable, Codable, Equatable {
    let setID: UUID
    let sessionID: UUID?
    let exerciseID: String
    let exerciseVersion: Int
    let finishedAt: Date
    let detectedReps: Int?
}

struct SavedSet: Sendable, Codable, Equatable {
    let draft: SetDraft
    let confirmedReps: Int
    let revision: Int
    let restUntil: Date?
}

protocol PhoneJournal: Sendable {
    func manualDraft(exerciseID: String) async throws(TrainingFailure) -> SetDraft
    func confirm(_ draft: SetDraft, reps: Int, expectedRevision: Int)
        async throws(TrainingFailure) -> SavedSet
    func delete(setID: UUID, expectedRevision: Int) async throws(TrainingFailure)
    func sets(in interval: DateInterval) async throws(TrainingFailure) -> [SavedSet]
}

enum CounterState: Sendable {
    case calibrating, counting(Int), paused(completed: Int, reason: String)
    case review(SetDraft), failed(TrainingFailure)
}

protocol PhoneCounter: Sendable {
    func start(exerciseID: String, frontCamera: Bool) async -> AsyncStream<CounterState>
    func finishSet() async
    func resume(setID: UUID) async
    func stop() async
}

struct WorkoutSummary: Sendable {
    let startedAt: Date
    let durationSeconds: TimeInterval
}

protocol PhoneHistory: Sendable {
    func workouts(in interval: DateInterval) async throws(TrainingFailure) -> [WorkoutSummary]
}
