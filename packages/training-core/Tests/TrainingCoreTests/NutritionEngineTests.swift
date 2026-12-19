import Foundation
import Testing
import TrainingCore

@Test func allTwentyFourSeedRecipesPassAtwaterConsistencyAndSingleAllergenSafety() {
    #expect(RecipeSeedCatalog.all.count == 24)

    for recipe in RecipeSeedCatalog.all {
        #expect(recipe.macros.atwaterDeviationRatio <= 0.01)
        #expect(!recipe.ingredients.isEmpty)
    }

    // 任意单一过敏原排除后，全部 5 个时段均至少剩余 >= 2 道安全菜谱
    for allergen in FoodAllergen.allCases {
        let prefs = DietaryPreferences(excludedAllergens: [allergen])
        for slot in MealSlot.allCases {
            let candidates = NutritionEngine.recommendRecipes(slot: slot, preferences: prefs)
            #expect(candidates.count >= 2)
            #expect(candidates.allSatisfy { !$0.allergens.contains(allergen) })
        }
    }

    // 纯素偏好下 5 个时段均至少 1 道安全菜谱
    let veganPrefs = DietaryPreferences(isVeganOnly: true)
    for slot in MealSlot.allCases {
        let veganCandidates = NutritionEngine.recommendRecipes(slot: slot, preferences: veganPrefs)
        #expect(!veganCandidates.isEmpty)
        #expect(veganCandidates.allSatisfy { $0.isVegan })
    }

    // F11 大豆排除：精确拦截 bf_02、lu_02、lu_03、lu_04、dn_04、ls_02
    let soyFreePrefs = DietaryPreferences(excludedAllergens: [.soy])
    let allSoyFreeIDs = Set(MealSlot.allCases.flatMap {
        NutritionEngine.recommendRecipes(slot: $0, preferences: soyFreePrefs).map(\.id)
    })
    for blocked in [
        "bf_02_egg_corn_soymilk",
        "lu_02_braised_beef_sweetpotato",
        "lu_03_shrimp_soba_cucumber",
        "lu_04_tofu_edamame_quinoa",
        "dn_04_tomato_egg_tofu_soup",
        "ls_02_warm_soymilk_tofu_cup"
    ] {
        #expect(!allSoyFreeIDs.contains(blocked))
    }
}

@Test func mealSlotRoutingScalingAndRawCookedShoppingMergeAreExact() throws {
    #expect(MealSlot.forLocalTime(hour: 6, minute: 0) == .breakfast)
    #expect(MealSlot.forLocalTime(hour: 10, minute: 29) == .breakfast)
    #expect(MealSlot.forLocalTime(hour: 10, minute: 30) == .lunch)
    #expect(MealSlot.forLocalTime(hour: 14, minute: 30) == .afternoonRefuel)
    #expect(MealSlot.forLocalTime(hour: 17, minute: 30) == .dinner)
    #expect(MealSlot.forLocalTime(hour: 21, minute: 0) == .lateLightSnack)
    #expect(MealSlot.forLocalTime(hour: 5, minute: 59) == .lateLightSnack)

    // 份量 1 -> 2 -> 1 基于原食谱计算无累积误差
    let oats = try #require(RecipeSeedCatalog.recipe(for: "bf_05_vegan_pea_berry_oats"))
    let doubled = try NutritionEngine.scaledIngredients(for: oats, servingsMultiplier: 2.0)
    let backToOne = try NutritionEngine.scaledIngredients(for: oats, servingsMultiplier: 1.0)
    #expect(doubled[0].grams == 100.0)
    #expect(backToOne[0].grams == 50.0)

    // 采购单：同食材+同生熟合并，生熟不同必须保持独立行
    let cookedRiceRecipe = RecipeDefinition(
        id: "test_cooked", slot: .lunch, nameZH: "熟饭测试", nameEN: "Cooked", prepMinutes: 5,
        allergens: [], isVegan: true, goalTags: [.maintain],
        macros: NutritionMacros(proteinGrams: 5, carbsGrams: 40, fatGrams: 1, kcal: 189),
        ingredients: [RecipeIngredient(name: "米饭", grams: 150, state: .cooked)]
    )
    let rawRiceRecipe = RecipeDefinition(
        id: "test_raw", slot: .dinner, nameZH: "生米测试", nameEN: "Raw", prepMinutes: 5,
        allergens: [], isVegan: true, goalTags: [.maintain],
        macros: NutritionMacros(proteinGrams: 5, carbsGrams: 40, fatGrams: 1, kcal: 189),
        ingredients: [RecipeIngredient(name: "米饭", grams: 100, state: .raw)]
    )
    let merged = NutritionEngine.mergeShoppingList(plannedMeals: [
        (cookedRiceRecipe, 2.0),
        (rawRiceRecipe, 1.0)
    ])
    #expect(merged.count == 2)
    #expect(merged.contains { $0.name == "米饭" && $0.state == .cooked && $0.totalAmount == 300.0 })
    #expect(merged.contains { $0.name == "米饭" && $0.state == .raw && $0.totalAmount == 100.0 })
}

@Test func recipeToolsDirectionsOptionalMacrosAndHydrationPlanMatchV3() throws {
    for recipe in RecipeSeedCatalog.all {
        #expect(!recipe.cookingTools.isEmpty)
        #expect(!recipe.directions.isEmpty)
        #expect(recipe.totalGrams > 0)
    }

    // 按厨具 + 用时筛选 + 每日确定性推荐
    let quickReadyPrefs = DietaryPreferences(maxPrepMinutes: 5, preferredTools: "即食")
    let snackRecs = NutritionEngine.recommendRecipes(slot: .afternoonRefuel, preferences: quickReadyPrefs)
    #expect(!snackRecs.isEmpty)
    #expect(snackRecs.allSatisfy { $0.cookingTools == "即食" && $0.prepMinutes <= 5 })
    #expect(NutritionEngine.dailyRecommendation(slot: .afternoonRefuel, preferences: quickReadyPrefs)?.id == snackRecs.first?.id)

    // 可空宏量校验：全空合法；填了蛋白却缺能量非法
    #expect(OptionalNutritionMacros().isValid)
    #expect(!OptionalNutritionMacros(proteinGrams: 25, kcal: nil).isValid)
    #expect(OptionalNutritionMacros(proteinGrams: 25, kcal: 200).isValid)

    // 饮水计划校验与提示
    let plan = try #require(HydrationPlanRecord(goalMilliliters: 2000, reminderMinutes: [600, 480, 600]))
    #expect(plan.reminderMinutes == [480, 600])
    #expect(plan.prompt(currentMilliliters: 500, hasDrinkSinceDue: false, currentMinute: 485) == "该喝水了")
    #expect(plan.prompt(currentMilliliters: 500, hasDrinkSinceDue: true, currentMinute: 485) == "下次 10:00")
    #expect(plan.prompt(currentMilliliters: 2000, hasDrinkSinceDue: false, currentMinute: 485) == "今日达标")
    #expect(HydrationPlanRecord(goalMilliliters: 0, reminderMinutes: [480]) == nil)
    #expect(HydrationPlanRecord(goalMilliliters: 2000, reminderMinutes: [1440]) == nil)
}
