import Foundation
import Testing
import TrainingCore
@testable import LymmaPhone

@MainActor
struct NutritionRefreshTests {
    private let day = Date.now
    private let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

    @Test func firstLoadAppliesSameIDRevisionAndExternalDeletion() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LocalNutritionStore(folder: folder)
        let session = FrontendSession(nutritionStore: store)
        #expect(session.mealLoadState == .loading)
        for _ in 0..<200 where session.mealLoadState == .loading {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(session.mealLoadState == .ready)
        #expect(IntakeHistory(endingAt: day, food: session.food).day(day).total.kcal == 2000)
        let id = UUID()
        let key = SportDates.key(day)
        func write(_ kcal: Double?, revision: Int) async throws -> FoodEntryRecord {
            try await store.confirmFlexibleFoodEntry(id: id, localDate: key, slot: .breakfast,
                title: "燕麦", recipeID: nil, grams: 150, baseWeightGrams: 100,
                macros: .init(kcal: kcal), photoDataList: [], expectedRevision: revision)
        }
        let blank = try await write(nil, revision: 0)
        await session.reloadMealsFromNutritionStore(today: day)
        #expect(session.food.records(on: day).first?.amount.kcal == nil)
        let updated = try await write(290, revision: blank.revision)
        await session.reloadMealsFromNutritionStore(today: day)
        await session.reloadMealsFromNutritionStore(today: day)
        #expect(session.food.records(on: day).map(\.id) == [id])
        #expect(session.food.records(on: day).first?.amount.kcal == 435)
        try await store.deleteFoodEntry(id: id, expectedRevision: updated.revision)
        await session.reloadMealsFromNutritionStore(today: day)
        #expect(session.food.records(on: day).isEmpty)
        #expect(IntakeHistory(endingAt: day, food: session.food).day(day).total.kcal == 2000)
    }

    @Test func lateRefreshCannotOverwriteEditsPhotosOrDeletion() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LocalNutritionStore(folder: folder)
        let session = FrontendSession(nutritionStore: store)
        let key = SportDates.key(day)
        var meal = MealEntry(slot: .lunch)
        meal.recordedAt = day
        meal.name = "午餐"
        meal.base.kcal = 240
        meal.photos = [MealAttachment(data: Data([1, 2, 3]))]
        session.saveMealEntryAndSync(meal)
        await session.reloadMealsFromNutritionStore(today: day)
        #expect(try await store.foodEntries(for: key).first?.effectiveOptionalMacros.kcal == 240)

        let (started, start) = AsyncStream<Void>.makeStream()
        let (release, finish) = AsyncStream<Void>.makeStream()
        let stale = Task {
            await session.reloadMealsFromNutritionStore(today: day) { store, dates in
                let snapshot = try await store.foodEntries(in: dates)
                start.finish()
                for await _ in release {}
                return snapshot
            }
        }
        for await _ in started {}
        meal.grams = 200
        session.saveMealEntryAndSync(meal)
        meal.grams = 150
        session.saveMealEntryAndSync(meal)
        await session.reloadMealsFromNutritionStore(today: day)
        finish.finish()
        await stale.value
        let refreshed = try #require(session.food.records(on: day).first)
        #expect(refreshed.grams == 150 && refreshed.amount.kcal == 360)
        #expect(refreshed.photos.map(\.id) == meal.photos.map(\.id))
        #expect(refreshed.recordedAt == day)
        #expect(try await store.foodEntries(for: key).first?.effectiveOptionalMacros.kcal == 360)
        session.removeMealEntryAndSync(meal)
        await session.reloadMealsFromNutritionStore(today: day)
        #expect(session.food.records(on: day).isEmpty)
        #expect(try await store.foodEntries(for: key).isEmpty)
    }

    @Test func savedPhotoSurvivesAddingCaloriesUntilExplicitRemoval() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LocalNutritionStore(folder: folder)
        let key = SportDates.key(day)
        let bytes = Data([7, 8, 9])
        let original = try await store.confirmFlexibleFoodEntry(
            localDate: key, slot: .breakfast, title: "早餐", photoDataList: [bytes]
        )
        let name = try #require(original.photoFileNames.first)
        let session = FrontendSession(nutritionStore: store)
        await session.reloadMealsFromNutritionStore(today: day)
        var unloaded = try #require(session.food.records(on: day).first)
        #expect(unloaded.unloadedPhotoNames == [name] && unloaded.photos.isEmpty)
        unloaded.base.kcal = 180
        session.saveMealEntryAndSync(unloaded)
        await session.reloadMealsFromNutritionStore(today: day)
        #expect(try await store.foodEntries(for: key).first?.photoFileNames == [name])
        let row = try #require(session.food.records(on: day).first)
        var loaded = try await session.mealForEditing(row)
        #expect(loaded.photos.map(\.data) == [bytes] && loaded.unloadedPhotoNames.isEmpty)
        loaded.grams = 150
        session.saveMealEntryAndSync(loaded)
        await session.reloadMealsFromNutritionStore(today: day)
        #expect(try await store.foodEntries(for: key).first?.photoFileNames == [name])
        #expect(try await store.loadMealPhotoData(fileName: name) == bytes)
        #expect(session.food.records(on: day).first?.amount.kcal == 270)
        loaded.photos.removeAll()
        session.saveMealEntryAndSync(loaded)
        await session.reloadMealsFromNutritionStore(today: day)
        #expect(try await store.foodEntries(for: key).first?.photoFileNames == [])
        #expect(try await store.loadMealPhotoData(fileName: name) == nil)
        session.removeMealEntryAndSync(loaded)
        await session.reloadMealsFromNutritionStore(today: day)
        await #expect(throws: TrainingFailure.staleRevision) { try await session.mealForEditing(row) }
    }

    @Test func unreadableMealsPreserveKnownValuesAndCanRetry() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LocalNutritionStore(folder: folder)
        let session = FrontendSession(nutritionStore: store)
        var meal = MealEntry(slot: .dinner)
        meal.recordedAt = day
        meal.name = "晚餐"
        meal.base.kcal = 330
        session.saveMealEntryAndSync(meal)
        await session.reloadMealsFromNutritionStore(today: day)
        let file = folder.appending(path: "nutrition.json")
        let good = try Data(contentsOf: file)
        try Data("invalid".utf8).write(to: file)
        await session.reloadMealsFromNutritionStore(today: day)
        #expect(session.mealLoadState == .failed)
        #expect(session.food.records(on: day).first?.amount.kcal == 330)
        meal.grams = 200
        session.saveMealEntryAndSync(meal)
        await session.reloadMealsFromNutritionStore(today: day)
        #expect(session.mealLoadState == .failed)
        #expect(session.food.records(on: day).first?.amount.kcal == 660)
        try good.write(to: file)
        await session.reloadMealsFromNutritionStore(today: day)
        #expect(session.mealLoadState == .ready)
        #expect(session.food.records(on: day).first?.amount.kcal == 660)
        #expect(try await store.foodEntries(for: SportDates.key(day)).first?.effectiveOptionalMacros.kcal == 660)
    }
}
