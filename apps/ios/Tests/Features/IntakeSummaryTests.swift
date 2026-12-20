import SwiftUI
import Testing
import TrainingCore
@testable import LymmaPhone

@MainActor struct IntakeSummaryTests {
    private func december20() throws -> Date {
        try #require(SportDates.calendar.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 12)))
    }

    private func screen(_ session: FrontendSession, on date: Date) -> some View {
        NavigationStack {
            NutritionView(inProfile: true, today: date)
                .navigationDestination(for: PhoneRoute.self) { _ in EmptyView() }
        }
        .environment(session)
    }

    @Test func captureTextOnlyThenCountedMeal() async throws {
        let date = try december20()
        let key = SportDates.key(date)
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = LocalNutritionStore(folder: directory)
        let text = try await store.confirmFlexibleFoodEntry(id: UUID(), localDate: key, slot: .breakfast,
            title: "早餐笔记", recipeID: nil, grams: 100, baseWeightGrams: 100, macros: .init(kcal: nil),
            photoDataList: [], expectedRevision: 0)
        let session = FrontendSession(nutritionStore: store)
        func summary() -> IntakeHistory.Day { IntakeHistory(endingAt: date, food: session.food).day(date) }
        // 从真实存储的首次加载开始，覆盖原先空值变为读数时的渲染。
        #expect(summary().total.kcal == nil)
        try await IsolatedPhoneLayout.capture(screen(session, on: date), "Intake-TextOnly",
                                              height: 1150, waitForComposition: true)
        let first = summary()
        #expect(first.total.energy == "2000" && !first.incomplete)
        #expect(first.independentPortions.count == 4 && first.portions.count == 5)
        #expect(session.food.records(on: date).map(\.id) == [text.id])
        #expect(session.food.records(on: date).first?.base.kcal == nil)
        #expect(try await store.foodEntries(for: key).count == 1)
        #expect(try await store.dailyCalorieGoal() == nil)

        _ = try await store.confirmFlexibleFoodEntry(id: UUID(), localDate: key, slot: .lunch,
            title: "午餐饭盒", recipeID: nil, grams: 150, baseWeightGrams: 100, macros: .init(kcal: 290),
            photoDataList: [], expectedRevision: 0)
        try await store.setDailyCalorieGoal(2100)
        try await IsolatedPhoneLayout.capture(screen(session, on: date), "Intake-CountedMeal",
                                              height: 1020, waitForComposition: true)
        let counted = summary()
        #expect(counted.total.energy == "435" && counted.incomplete)
        #expect(counted.independentPortions.isEmpty && counted.portions.count == 2)
        #expect(session.food.goal == 2100 && session.food.records(on: date).count == 2)
        #expect(try await store.foodEntries(for: key).count == 2)
    }

    @Test func captureEmptyAccountDarkLargeType() async throws {
        let date = try december20()
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = LocalNutritionStore(folder: directory)
        let session = FrontendSession(nutritionStore: store)
        let view = screen(session, on: date).environment(\.dynamicTypeSize, .accessibility1)
        try await IsolatedPhoneLayout.capture(view, "Intake-Empty-Dark", width: 375, height: 1280,
                                              waitForComposition: true)
        let reading = IntakeHistory(endingAt: date, food: session.food).day(date)
        #expect(reading.total.energy == "2000" && reading.independentPortions.count == 4)
        #expect(!reading.hasMeal && session.food.goal == nil)
        #expect(try await store.foodEntries(for: SportDates.key(date)).isEmpty)
        #expect(try await store.dailyCalorieGoal() == nil)
    }
}
