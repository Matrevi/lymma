import Foundation
import TrainingCore

/// iPhone 端记餐、餐食照片、饮水与饮水计划、排餐撤销与采购清单契约（PB → PF）。
protocol PhoneNutritionStore: Sendable {
    func preferences() async throws(TrainingFailure) -> DietaryPreferences
    func updatePreferences(_ preferences: DietaryPreferences) async throws(TrainingFailure)

    func dailyCalorieGoal() async throws(TrainingFailure) -> Int?
    func setDailyCalorieGoal(_ goal: Int?) async throws(TrainingFailure)

    func hydrationPlan() async throws(TrainingFailure) -> HydrationPlanRecord?
    func saveHydrationPlan(_ plan: HydrationPlanRecord?) async throws(TrainingFailure)

    func recommendRecipes(for slot: TrainingCore.MealSlot, goal: FitnessGoal?) async throws(TrainingFailure) -> [RecipeDefinition]
    func dailyRecommendation(for slot: TrainingCore.MealSlot, goal: FitnessGoal?) async throws(TrainingFailure) -> RecipeDefinition?

    func foodEntries(for localDate: String) async throws(TrainingFailure) -> [FoodEntryRecord]
    func foodEntries(in dates: Set<String>) async throws(TrainingFailure) -> [FoodEntryRecord]
    func confirmFoodEntry(
        id: UUID,
        localDate: String,
        slot: TrainingCore.MealSlot,
        title: String,
        recipeID: String?,
        baseMacros: NutritionMacros,
        servingsMultiplier: Double,
        expectedRevision: Int
    ) async throws(TrainingFailure) -> FoodEntryRecord
    func confirmFlexibleFoodEntry(
        id: UUID,
        localDate: String,
        slot: TrainingCore.MealSlot,
        title: String,
        recipeID: String?,
        grams: Int,
        baseWeightGrams: Int,
        macros: OptionalNutritionMacros,
        photoDataList: [Data],
        expectedRevision: Int
    ) async throws(TrainingFailure) -> FoodEntryRecord
    func loadMealPhotoData(fileName: String) async throws(TrainingFailure) -> Data?
    func deleteFoodEntry(id: UUID, expectedRevision: Int) async throws(TrainingFailure)

    func waterEntries(for localDate: String) async throws(TrainingFailure) -> [WaterEntryRecord]
    func waterEntries(in dates: Set<String>) async throws(TrainingFailure) -> [WaterEntryRecord]
    func logWater(localDate: String, milliliters: Int, recordedAt: Date) async throws(TrainingFailure) -> WaterEntryRecord
    @discardableResult
    func undoLastWater(for localDate: String) async throws(TrainingFailure) -> WaterEntryRecord?
    func deleteWaterEntry(id: UUID) async throws(TrainingFailure)

    func dailySummary(for localDate: String) async throws(TrainingFailure) -> DailyNutritionSummary
    func optionalDailySummary(for localDate: String) async throws(TrainingFailure) -> OptionalDailyNutritionSummary

    func plannedMeals() async throws(TrainingFailure) -> [PlannedMealSlot]
    func schedulePlannedMeal(
        localDate: String,
        slot: TrainingCore.MealSlot,
        recipeID: String,
        servings: Double
    ) async throws(TrainingFailure) -> PlannedMealSlot
    func scheduleAgentMeals(_ drafts: [AgentMealSwapDraft], cardID: UUID) async throws(TrainingFailure) -> [PlannedMealSlot]
    func removePlannedMeal(id: UUID) async throws(TrainingFailure)
    func canUndoPlanChange() async throws(TrainingFailure) -> Bool
    @discardableResult
    func undoLastPlanChange() async throws(TrainingFailure) -> Bool

    func shoppingList(forDates dates: Set<String>) async throws(TrainingFailure) -> [ShoppingListItem]
    func checkedShoppingKeys() async throws(TrainingFailure) -> Set<String>
    func setShoppingItemChecked(_ key: String, checked: Bool) async throws(TrainingFailure)
    func clearCheckedShoppingItems() async throws(TrainingFailure)
}

extension PhoneNutritionStore {
    func waterEntries(in dates: Set<String>) async throws(TrainingFailure) -> [WaterEntryRecord] {
        var rows: [WaterEntryRecord] = []
        for date in dates.sorted() { rows += try await waterEntries(for: date) }
        return rows
    }

    func foodEntries(in dates: Set<String>) async throws(TrainingFailure) -> [FoodEntryRecord] {
        var rows: [FoodEntryRecord] = []
        for date in dates.sorted() { rows += try await foodEntries(for: date) }
        return rows
    }
}
