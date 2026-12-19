import Foundation
import Testing
import TrainingCore
@testable import LymmaPhone

@Test func nutritionStoreSeparatesPlannedFromActualEnforcesAllergensAndPreservesHistory() async throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }

    let store = LocalNutritionStore(folder: folder)
    let today = "2026-12-19"

    // 1. 设置大豆过敏后，禁止将含大豆菜谱排入计划
    try await store.updatePreferences(DietaryPreferences(excludedAllergens: [.soy]))
    await #expect(throws: TrainingFailure.invalidInput) {
        _ = try await store.schedulePlannedMeal(localDate: today, slot: .lunch, recipeID: "lu_04_tofu_edamame_quinoa")
    }

    // 2. 排入安全菜谱并检查：计划餐绝不计入当日实际摄入，但会进入采购单
    _ = try await store.schedulePlannedMeal(localDate: today, slot: .lunch, recipeID: "lu_01_chicken_rice_broccoli", servings: 1.5)
    let summaryBeforeEat = try await store.dailySummary(for: today)
    #expect(summaryBeforeEat.confirmedMealCount == 0)
    #expect(summaryBeforeEat.totalKcal == 0)

    let shopping = try await store.shoppingList(forDates: [today])
    #expect(shopping.contains { $0.name == "去皮鸡胸肉" && $0.state == .raw && $0.totalAmount == 225.0 })

    // 3. 确认吃下 1 餐 + 改份量 1.5x（替换旧贡献）+ 饮水 500 mL
    let mealID = UUID()
    let base = NutritionMacros(proteinGrams: 20, carbsGrams: 30, fatGrams: 10, kcal: 290)
    let first = try await store.confirmFoodEntry(
        id: mealID,
        localDate: today,
        slot: .dinner,
        title: "示例快手餐",
        baseMacros: base,
        servingsMultiplier: 1.0,
        expectedRevision: 0
    )
    let edited = try await store.confirmFoodEntry(
        id: mealID,
        localDate: today,
        slot: .dinner,
        title: "示例快手餐",
        baseMacros: base,
        servingsMultiplier: 1.5,
        expectedRevision: first.revision
    )
    #expect(edited.revision == 2)
    _ = try await store.logWater(localDate: today, milliliters: 500)

    // 4. 修改过敏原偏好不改写既有历史实际摄入
    try await store.updatePreferences(DietaryPreferences(excludedAllergens: [.soy, .dairy], isVeganOnly: true))
    let reopened = LocalNutritionStore(folder: folder)
    let summaryAfter = try await reopened.dailySummary(for: today)
    #expect(summaryAfter.confirmedMealCount == 1)
    #expect(abs(summaryAfter.totalKcal - 435.0) < 0.01)
    #expect(abs(summaryAfter.totalProteinGrams - 30.0) < 0.01)
    #expect(summaryAfter.totalWaterMilliliters == 500)
}
