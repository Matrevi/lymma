public enum TrainingFailure: Error, Sendable, Equatable {
    case denied, unavailable, invalidInput, staleRevision
    case interrupted, saveFailed, damagedStore
}
