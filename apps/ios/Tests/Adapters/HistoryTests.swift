import Foundation
import Testing
import TrainingCore
@testable import LymmaPhone

private final class FakeHealthSource: HealthWorkoutDataSource, @unchecked Sendable {
    let available: Bool
    let authError: TrainingFailure?
    let result: Result<[RawHealthWorkout], TrainingFailure>
    private(set) var authRequestedCount = 0

    init(
        available: Bool,
        authError: TrainingFailure? = nil,
        result: Result<[RawHealthWorkout], TrainingFailure>
    ) {
        self.available = available
        self.authError = authError
        self.result = result
    }

    func isAvailable() -> Bool { available }

    func requestReadAuthorization() async throws(TrainingFailure) {
        authRequestedCount += 1
        if let authError {
            throw authError
        }
    }

    func fetchWorkouts(in interval: DateInterval) async throws(TrainingFailure) -> [RawHealthWorkout] {
        switch result {
        case .success(let items): return items
        case .failure(let error): throw error
        }
    }
}

@Test func deduplicatesBySystemIDAndEnforcesHalfOpenInterval() async throws {
    let start = Date(timeIntervalSince1970: 1_766_016_000) // 2026-12-18T00:00:00Z
    let end = start.addingTimeInterval(86_400)
    let interval = DateInterval(start: start, end: end)
    let duplicateID = UUID()
    let secondID = UUID()

    let source = FakeHealthSource(available: true, result: .success([
        RawHealthWorkout(systemID: duplicateID, startedAt: start.addingTimeInterval(3_600), durationSeconds: 1_500),
        RawHealthWorkout(systemID: duplicateID, startedAt: start.addingTimeInterval(3_600), durationSeconds: 1_500),
        RawHealthWorkout(systemID: secondID, startedAt: start, durationSeconds: 900), // 含起点
        RawHealthWorkout(systemID: UUID(), startedAt: end, durationSeconds: 600),     // 不含终点
        RawHealthWorkout(systemID: UUID(), startedAt: start.addingTimeInterval(-1), durationSeconds: 600)
    ]))

    let history = HealthKitHistory(source: source)
    let workouts = try await history.workouts(in: interval)
    #expect(workouts.count == 2)
    #expect(workouts[0].startedAt == start.addingTimeInterval(3_600))
    #expect(workouts[0].durationSeconds == 1_500)
    #expect(workouts[1].startedAt == start)
    #expect(workouts[1].durationSeconds == 900)
}

@Test func emptyHealthResultsDoNotInferDeniedAndPropagatesUnavailable() async throws {
    let interval = DateInterval(start: Date(timeIntervalSince1970: 1_766_016_000), duration: 86_400)

    let emptyHistory = HealthKitHistory(source: FakeHealthSource(available: true, result: .success([])))
    #expect(try await emptyHistory.workouts(in: interval).isEmpty)

    let unavailableHistory = HealthKitHistory(source: FakeHealthSource(available: false, result: .success([])))
    await #expect(throws: TrainingFailure.unavailable) {
        try await unavailableHistory.workouts(in: interval)
    }

    let deniedHistory = HealthKitHistory(source: FakeHealthSource(available: true, result: .failure(.denied)))
    await #expect(throws: TrainingFailure.denied) {
        try await deniedHistory.workouts(in: interval)
    }
}

@Test func explicitReadAuthorizationRespectsAvailabilityAndNeverRunsOnInit() async throws {
    let availableSource = FakeHealthSource(available: true, result: .success([]))
    let history = HealthKitHistory(source: availableSource)
    #expect(availableSource.authRequestedCount == 0)

    try await history.requestReadAuthorization()
    #expect(availableSource.authRequestedCount == 1)

    let unavailableSource = FakeHealthSource(available: false, result: .success([]))
    let unavailableHistory = HealthKitHistory(source: unavailableSource)
    await #expect(throws: TrainingFailure.unavailable) {
        try await unavailableHistory.requestReadAuthorization()
    }
    #expect(unavailableSource.authRequestedCount == 0)
}
