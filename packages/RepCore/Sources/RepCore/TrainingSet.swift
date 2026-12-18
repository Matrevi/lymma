import Foundation

/// This is a confirmed set, independent from any system workout or HealthKit sample.
public struct TrainingSet: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let finishedAt: Date
    public let detectedReps: Int?
    public let confirmedReps: Int

    public init?(id: UUID = UUID(), finishedAt: Date = Date(), detectedReps: Int?, confirmedReps: Int) {
        guard (1...999).contains(confirmedReps),
              detectedReps.map({ $0 >= 0 }) ?? true else { return nil }
        self.id = id
        self.finishedAt = finishedAt
        self.detectedReps = detectedReps
        self.confirmedReps = confirmedReps
    }
}

/// Explicit projection for the optional private backup protocol, never for a social feed.
public struct SetSummary: Encodable, Equatable, Sendable {
    public let schema = 1
    public let exercise = "bodyweight-squat"
    public let id: UUID
    public let finishedAt: Date
    public let reps: Int

    public init(_ set: TrainingSet) {
        id = set.id
        finishedAt = set.finishedAt
        reps = set.confirmedReps
    }
}
