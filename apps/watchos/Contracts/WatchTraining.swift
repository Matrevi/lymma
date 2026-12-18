import Foundation
import TrainingCore

enum WorkoutPhase: Sendable, Equatable {
    case idle, requestingAccess, running, paused, ending, saved
    case interrupted, failed(TrainingFailure)
}

struct WorkoutSnapshot: Sendable {
    let sessionID: UUID?
    let phase: WorkoutPhase
    let elapsedMs: Int64
    let heartRateBPM: Double?
    let activeKcal: Double?
    let lastConfirmedReps: Int?
    let restUntil: Date?
}

protocol WatchTraining: Sendable {
    func snapshots() async -> AsyncStream<WorkoutSnapshot>
    func startStrength() async
    func pause() async
    func resume() async
    func finishAndSave() async
}
