import SwiftUI
import Testing
import TrainingCore
@testable import LymmaPhone

@MainActor struct DinnerRecommendationTests {
    private func day(_ number: Int, hour: Int = 8) throws -> Date {
        try #require(SportDates.calendar.date(from: DateComponents(year: 2026, month: 12, day: number, hour: hour)))
    }

    @Test func dinnerHasFiveRecipesAtAnyHourWithoutLoggingMeals() throws {
        let morning = try day(20)
        let evening = try day(20, hour: 19)
        var diary = MealDiary()
        let original = IntakeHistory(endingAt: morning, food: diary).day(morning)
        let options = diary.recommendationOptions(on: morning)
        #expect(options.count == 5 && Set(options.map(\.id)).count == 5)
        #expect(options.map(\.id) == diary.recommendationOptions(on: evening).map(\.id))
        #expect(options.first?.id == "dn_02_stirfry_beef_broccoli_rice")
        #expect(options.first?.name != original.portions.first { $0.slot == .dinner }?.name)
        let next = try day(21)
        #expect(diary.recommendationOptions(on: next).first?.id != options.first?.id)
        #expect(MealDiary(previewContent: true).recommendation?.id == "dn_01_salmon_quinoa_asparagus")
        for dish in options {
            #expect(dish.slot == .dinner && dish.base.kcal != nil && dish.base.protein != nil)
            #expect(!dish.directions.isEmpty && !dish.ingredients.isEmpty)
            #expect(Dish.resolve(recipeID: dish.id)?.photo == dish.photo)
        }
        diary.selectedSlot = .lunch
        #expect(diary.recommendationOptions(on: morning).first?.slot == .lunch)
        diary.selectedSlot = .dinner
        #expect(diary.recommendationOptions(on: morning).map(\.id) == options.map(\.id))
        #expect(diary.entries.isEmpty && diary.plans.isEmpty && diary.shopping.isEmpty)
        #expect(IntakeHistory(endingAt: morning, food: diary).day(morning).total.kcal == original.total.kcal)
    }

    @Test func dinnerHonorsTodayPlansDraftsAndEveryFilter() throws {
        let today = try day(20)
        let tomorrow = try day(21)
        let salmon = try #require(Dish.resolve(recipeID: "dn_01_salmon_quinoa_asparagus"))
        let chicken = try #require(Dish.resolve(recipeID: "dn_03_steamed_chicken_yam_bokchoy"))
        var diary = MealDiary()
        diary.setAIRecommendedMeals(from: [
            .init(localDate: "2026-12-21", slot: .dinner, recipeID: salmon.id),
            .init(localDate: "2026-12-20", slot: .dinner, recipeID: chicken.id)
        ])
        #expect(diary.recommendationOptions(on: today).first?.id == chicken.id)
        #expect(diary.dailyMealRecommendations(on: tomorrow).first?.dish.id == salmon.id)
        let plan = ScheduledDish(dish: salmon, day: 0, servings: 2)
        diary.schedule(plan, today: today)
        #expect(diary.recommendationOptions(on: today).first?.id == salmon.id)
        #expect(diary.dailyMealRecommendations(on: today).first?.servings == 2)
        diary.filters.excluded = [.seafood]
        #expect(diary.recommendationOptions(on: today).first?.id == chicken.id)
        #expect(diary.dailyMealRecommendations(on: tomorrow).isEmpty)
        diary.filters.minutes = 15
        #expect(diary.dailyMealRecommendations(on: today).isEmpty)
        #expect(diary.recommendationOptions(on: today).allSatisfy { $0.minutes <= 15 && $0.id != salmon.id })
        diary.filters.minutes = 0
        diary.filters.tools = "蒸锅"
        #expect(diary.recommendationOptions(on: today).map(\.id) == [chicken.id])
        diary.filters.tools = ""
        diary.filters.veganOnly = true
        #expect(diary.recommendationOptions(on: today).map(\.id) == ["dn_05_vegan_lentil_mushroom_quinoa"])
        diary.filters.avoiding = "藜麦"
        #expect(diary.recommendationOptions(on: today).isEmpty)
        #expect(diary.plans.count == 1 && diary.entries.isEmpty)
        diary.filters = FoodFilters()
        diary.unschedule(plan.id)
        #expect(diary.dailyMealRecommendations(on: today).first?.dish.id == chicken.id)
        diary.setAIRecommendedMeals(from: [])
        #expect(diary.dailyMealRecommendations(on: today).isEmpty)
    }

    @Test func manualAndSyncedDinnersStayOnTheirLocalDates() throws {
        let today = try day(20)
        let tomorrow = try day(21)
        let later = try day(22)
        let salmon = try #require(Dish.resolve(recipeID: "dn_01_salmon_quinoa_asparagus"))
        let chicken = try #require(Dish.resolve(recipeID: "dn_03_steamed_chicken_yam_bokchoy"))
        var diary = MealDiary()
        diary.schedule(ScheduledDish(dish: salmon, day: 0, servings: 1), today: today)
        #expect(diary.dailyMealRecommendations(on: tomorrow).isEmpty)
        diary.schedule(ScheduledDish(dish: chicken, day: 2, servings: 1), today: today)
        diary.schedule(ScheduledDish(dish: salmon, day: 0, servings: 2), today: tomorrow)
        #expect(diary.dailyMealRecommendations(on: later).first?.dish.id == chicken.id)
        #expect(diary.dailyMealRecommendations(on: today).isEmpty)
        let future = PlannedMealSlot(id: UUID(), localDate: "2026-12-22", slot: .dinner,
                                     recipeID: salmon.id, servings: 1)
        diary.setAIRecommendedMeals(from: [.init(localDate: future.localDate, slot: .dinner, recipeID: salmon.id)])
        diary.merge(plannedMeals: [future], today: today, replaceWindow: true)
        #expect(diary.dailyMealRecommendations(on: today).isEmpty)
        #expect(diary.dailyMealRecommendations(on: later).first?.dish.id == salmon.id)
        #expect(diary.plans.first?.day == 2)
        diary.merge(plannedMeals: [], today: today, replaceWindow: true)
        #expect(diary.dailyMealRecommendations(on: later).isEmpty && diary.entries.isEmpty)
    }

    @Test func captureDinnerRecommendationAndRecipe() async throws {
        let today = try day(20)
        let session = FrontendSession()
        let card = MealRecommendationCard(today: today, open: { _ in }, filters: {}, catalog: {})
            .padding(16).background(Palette.homeCanvas).environment(session)
        try await IsolatedPhoneLayout.capture(card, "Dinner-Recommendation", height: 340)
        try await IsolatedPhoneLayout.capture(card.environment(\.dynamicTypeSize, .accessibility1),
                                              "Dinner-Recommendation-Dark", height: 735)
        let dish = try #require(session.food.recommendationOptions(on: today).first)
        let detail = NavigationStack {
            RecipeDetail(dish: dish, servings: 1).navigationBarTitleDisplayMode(.inline)
        }.environment(session)
        try await IsolatedPhoneLayout.capture(detail, "Dinner-Recipe", height: 900)
        session.food.selectedSlot = .lunch
        try await IsolatedPhoneLayout.capture(card, "Dinner-Shortcut", height: 360)
        #expect(session.food.plans.isEmpty && session.food.entries.isEmpty)
    }
}
