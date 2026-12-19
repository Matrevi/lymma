import Foundation
import TrainingCore

/// 随本机草稿一起确认。仅保留次数、阶段时长和规则编号，不存帧或关节坐标。
struct CameraSetReview: Sendable, Codable, Equatable {
    let evaluated: Int
    let clean: Int
    let concentricSeconds: Double
    let eccentricSeconds: Double
    let cueIDs: [String]

    init?(_ summaries: [RepEvaluationSummary]) {
        guard !summaries.isEmpty else { return nil }
        evaluated = summaries.count
        clean = summaries.filter(\.isClean).count
        concentricSeconds = summaries.reduce(0.0) { $0 + Double($1.concentricMs) / 1000 }
        eccentricSeconds = summaries.reduce(0.0) { $0 + Double($1.eccentricMs) / 1000 }
        cueIDs = Set(summaries.flatMap(\.triggeredCues).map(\.rawValue)).sorted()
    }
}

struct SetDraft: Sendable, Codable, Equatable {
    let setID: UUID
    let sessionID: UUID?
    let exerciseID: String
    let exerciseVersion: Int
    let finishedAt: Date
    let detectedReps: Int?
    var cameraReview: CameraSetReview?
}

struct SavedSet: Sendable, Codable, Equatable {
    let draft: SetDraft
    let confirmedReps: Int
    let revision: Int
    let restUntil: Date?
}

protocol PhoneJournal: Sendable {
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
    func startAutomatic() async -> AsyncStream<CounterState>
    func nextSet() async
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
