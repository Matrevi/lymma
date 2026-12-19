import Foundation
import Testing
import TrainingCore
@testable import LymmaPhone

@Test func planStorePersistsProfileAndConfirmedWeeklyChanges() async throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }

    let store = LocalPlanStore(folder: folder)
    let profile = TrainingProfile(goal: .muscleGain, daysPerWeek: 3, experience: .beginner, equipmentEnvironment: .dumbbellHome)
    let initialPlan = try await store.saveProfile(profile)
    #expect(initialPlan.days.filter { !$0.isRestDay }.count == 3)

    let correction = PlanOperation.setRestDay(weekday: .wednesday, isRestDay: true)
    await #expect(throws: TrainingFailure.staleRevision) {
        _ = try await store.applyPlanOperations([correction], expectedRevision: 0)
    }
    #expect(try await store.weeklyPlan() == initialPlan)
    let updated = try await store.applyPlanOperations([correction], expectedRevision: initialPlan.revision)
    #expect(updated.revision == initialPlan.revision + 1)
    #expect(updated.days.first { $0.weekday == .wednesday }?.isRestDay == true)
    let reopened = LocalPlanStore(folder: folder)
    #expect(try await reopened.weeklyPlan() == updated)
}
