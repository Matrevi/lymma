import Testing
import UIKit
@testable import LymmaPhone

@MainActor @Test func nutritionLibraryCoversFiveSlotsAndTwoAtlases() throws {
    #expect(PhonePage.allCases.map(\.label) == ["首页", "运动", "饮食", "社群", "我的"])
    #expect(Set(Dish.catalog.map(\.id)).count == 24)
    #expect(Set(Dish.catalog.map(\.photo)) == Set(0..<24))
    #expect(Dish.catalog.allSatisfy { !$0.ingredients.isEmpty && $0.grams > 0 && !$0.directions.isEmpty })
    for name in ["lymma-food-early", "lymma-food-late"] {
        let size = try #require(UIImage(named: name)?.size)
        #expect(size.width * 3 == size.height * 4)
    }
    let preferences = PhonePreferences(startup: .nutrition)
    let data = try JSONEncoder().encode(preferences)
    #expect(try JSONDecoder().decode(PhonePreferences.self, from: data) == preferences)
}

@Test func nutritionUsesOnlyConfirmedEntries() throws {
    var diary = MealDiary()
    #expect(diary.total.kcal == 926)
    #expect(diary.total.protein == 77.1)
    #expect(diary.total.carbs == 120.5)
    #expect(diary.total.fat == 15.1)
    let salmon = try #require(diary.choices(for: .dinner).first)
    var entry = MealEntry(salmon)
    entry.grams = 0
    diary.save(entry)
    #expect(diary.total.kcal == 926)
    entry.grams = salmon.grams * 2
    diary.save(entry)
    diary.save(entry)
    #expect(diary.total.kcal == 1968)
    entry.grams = salmon.grams
    diary.save(entry)
    #expect(diary.total.kcal == 1447)
    diary.remove(entry.id)
    diary.drink(500)
    diary.drink(250)
    #expect(diary.water == 2000)
    diary.undoDrink()
    diary.undoDrink()
    diary.undoDrink()
    #expect(diary.water == 1250)
    #expect(diary.total.kcal == 926)
    var custom = MealEntry(slot: .lunch)
    custom.name = "自制餐"
    custom.base.kcal = 100
    diary.save(custom)
    #expect(diary.total.kcal == 1026 && diary.total.protein == nil)
}

@Test func mealFiltersAreAppliedBeforePickingOrPlanning() throws {
    var diary = MealDiary()
    for item in FoodLimit.allCases {
        diary.filters.excluded = [item]
        for slot in MealSlot.allCases {
            let choices = diary.choices(for: slot)
            #expect(!choices.isEmpty)
            #expect(choices.allSatisfy { !$0.allergens.contains(item) })
        }
    }
    diary.filters.excluded = [.soy]
    #expect(Dish.catalog.filter { !diary.filters.allows($0) }.count == 6)
    diary.filters.veganOnly = true
    for slot in MealSlot.allCases {
        #expect(diary.choices(for: slot).first?.vegan == true)
    }
    diary.filters.minutes = 1
    #expect(diary.choices(for: .dinner).isEmpty)
    #expect(diary.filters.excluded == [.soy])
    #expect(diary.total.kcal == 926)
    #expect(MealSlot.at(minutes: 359) == .late)
    #expect(MealSlot.at(minutes: 360) == .breakfast)
    #expect(MealSlot.at(minutes: 630) == .lunch)
    #expect(MealSlot.at(minutes: 870) == .snack)
    #expect(MealSlot.at(minutes: 1050) == .dinner)
    #expect(MealSlot.at(minutes: 1260) == .late)
}

@Test func shoppingUsesPlansAndKeepsPreparationSeparate() throws {
    var diary = MealDiary()
    let dinner = try #require(diary.choices(for: .dinner).first)
    var meal = ScheduledDish(dish: dinner, day: 0, servings: 2)
    diary.schedule(meal)
    diary.schedule(meal)
    #expect(diary.plans.count == 1)
    #expect(diary.shopping.count == 3)
    #expect(diary.shopping.allSatisfy { $0.grams == 300 })
    meal.day = 1
    diary.schedule(meal)
    #expect(diary.shopping.allSatisfy { $0.grams == 600 })
    diary.undoSchedule()
    #expect(diary.shopping.allSatisfy { $0.grams == 300 })
    diary.filters.excluded = [.seafood]
    #expect(diary.shopping.isEmpty)
    #expect(diary.plans.count == 1 && diary.total.kcal == 926)
    diary.schedule(meal)
    #expect(diary.plans.count == 1)
    let fresh = Ingredient(name: "食材", grams: 100, cooked: false)
    let cooked = Ingredient(name: "食材", grams: 100, cooked: true)
    #expect(fresh.id != cooked.id)
}
