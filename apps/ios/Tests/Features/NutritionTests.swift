import Testing
import UIKit
@testable import LymmaPhone

@Test func firstMealDistinguishesEmptyTotalsFromUnknownNutrients() {
    var diary = MealDiary()
    #expect(diary.total.kcal == 0 && diary.total.protein == 0 && diary.total.carbs == 0 && diary.total.fat == 0)
    #expect(diary.water == 0)
    #expect(diary.recommendation?.slot == .dinner)
    #expect(diary.entries.isEmpty && diary.plans.isEmpty)
    #expect(!diary.choices().isEmpty)
    var lunch = MealEntry(slot: .lunch)
    lunch.name = "杂粮饭"
    diary.save(lunch)
    #expect(diary.total.kcal == nil && diary.total.protein == nil)
    lunch.base.kcal = 120
    diary.save(lunch)
    #expect(diary.total.kcal == 120 && diary.total.protein == nil)
    diary.remove(lunch.id)
    #expect(diary.total.kcal == 0)
    #expect(MealDiary(previewContent: true).recommendation != nil)
}

@MainActor @Test func nutritionLibraryCoversFiveSlotsAndTwoAtlases() throws {
    #expect(PhonePage.allCases.map(\.label) == ["运动", "健康", "社交"])
    #expect(Set(Dish.catalog.map(\.id)).count == 24)
    #expect(Set(Dish.catalog.map(\.photo)) == Set(0..<24))
    #expect(Dish.catalog.allSatisfy { !$0.ingredients.isEmpty && $0.grams > 0 && !$0.directions.isEmpty })
    for name in ["lymma-food-early", "lymma-food-late"] {
        let size = try #require(UIImage(named: name)?.size)
        #expect(size.width * 3 == size.height * 4)
    }
    let preferences = PhonePreferences(startup: .health)
    let data = try JSONEncoder().encode(preferences)
    #expect(try JSONDecoder().decode(PhonePreferences.self, from: data) == preferences)
}

@Test func nutritionUsesOnlyConfirmedEntries() throws {
    var diary = MealDiary(previewContent: true)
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
    var diary = MealDiary(previewContent: true)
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
    var diary = MealDiary(previewContent: true)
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

@Test func notesAndPicturesDoNotInventNutrition() {
    var food = MealDiary(previewContent: true)
    var note = MealEntry(slot: .lunch)
    note.name = "  \n"
    #expect(!note.valid)
    note.name = "跑完吃了一碗面"
    food.save(note)
    #expect(food.total.kcal == 926 && food.total.protein == 77.1)
    #expect(MealDiary.intake([note]).kcal == nil)
    note.photos = [MealAttachment(data: Data([1, 2]))]
    note.name = ""
    food.save(note)
    #expect(food.records.last?.photos.count == 1)
    #expect(food.records.filter { $0.id == note.id }.count == 1)
    note.base.fat = 5
    #expect(!note.valid)
    note.base.kcal = 230
    food.save(note)
    #expect(food.total.kcal == 1156 && food.total.carbs == nil)
    note.photos = (0...MealAttachment.limit).map { _ in MealAttachment(data: Data([3])) }
    #expect(!note.valid)
    food.remove(note.id)
    #expect(food.total.kcal == 926)
}

@Test func hydrationAdvancesOnlyWithTodaysDrinks() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(secondsFromGMT: 28800))
    let start = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 18)))
    func at(_ minute: Int) -> Date { start.addingTimeInterval(Double(minute * 60)) }
    let plan = try #require(HydrationPlan(goal: 2000, minutes: [900, 480, 480]))
    #expect(plan.minutes == [480, 900])
    #expect(HydrationPlan(goal: 0, minutes: []) == nil)
    #expect(HydrationPlan(goal: 2000, minutes: [1440]) == nil)
    var log = HydrationLog(sampleDay: start)
    func prompt(_ minute: Int) -> String { plan.prompt(for: log, at: at(minute), calendar: calendar) }
    #expect(prompt(475) == "下次 08:00")
    #expect(prompt(480) == "该喝水了")
    #expect(prompt(495) == "下次 15:00")
    #expect(plan.remainingFraction(after: 1250) == 0.375)
    log.add(250, at: at(480))
    #expect(prompt(481) == "下次 15:00")
    #expect(prompt(900) == "该喝水了")
    log.add(500, at: at(901))
    #expect(prompt(901) == "今日达标")
    log.add(250, at: at(902))
    #expect(log.amount(on: at(902), calendar: calendar) == 2250)
    #expect(plan.remainingFraction(after: 2250) == 0)
    log.undo(on: at(903), calendar: calendar)
    log.undo(on: at(903), calendar: calendar)
    #expect(prompt(903) == "该喝水了")
    #expect(prompt(916) == "明天 08:00")
    let quiet = try #require(HydrationPlan(goal: 2000, minutes: []))
    #expect(quiet.prompt(for: log, at: at(920), calendar: calendar) == "完成 75%")
    #expect(log.amount(on: at(1440), calendar: calendar) == 0)
    log.undo(on: at(1440), calendar: calendar)
    #expect(log.amount(on: at(1439), calendar: calendar) == 1500)
}

@MainActor @Test func hydrationSavesOnlyThePlan() throws {
    let name = "test.water." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    let session = FrontendSession(defaults: defaults)
    let plan = try #require(HydrationPlan(goal: 1800, minutes: [480, 600]))
    session.saveWaterPlan(plan)
    session.food.drink(250)
    let reopened = FrontendSession(defaults: defaults)
    #expect(reopened.waterPlan == plan)
    #expect(reopened.food.water == 0)
    #expect(reopened.hasWaterPlan)
}
