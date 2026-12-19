import XCTest

@MainActor final class NutritionUITests: XCTestCase {
    private func start() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-test-journal", UUID().uuidString, "-test-signed-in", "-preview-content", "-AppleLanguages", "(zh-Hans)"]
        app.launch()
        let tabs = app.tabBars.firstMatch
        XCTAssertTrue(tabs.buttons["健康"].waitForExistence(timeout: 10))
        XCTAssertEqual(tabs.buttons.allElementsBoundByIndex.map(\.label), ["运动", "健康", "社交"])
        app.openHealthTools(food: true)
        XCTAssertTrue(app.buttons["intakeGoal"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.navigationBars["饮食"].exists)
        return app
    }

    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<5 {
            if element.exists && element.isHittable { return }
            app.swipeUp()
        }
        XCTAssertTrue(element.isHittable)
    }

    private func capture(_ app: XCUIApplication, _ name: String) {
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = "Lymma-" + name
        image.lifetime = .keepAlways
        add(image)
    }

    func testIntakeAndWater() {
        let app = start()
        let goal = app.buttons["intakeGoal"]
        XCTAssertTrue(goal.label.contains("926"))
        XCTAssertEqual(goal.value as? String, "目标 2000 大卡")
        capture(app, "nutrition")
        let add = app.buttons["water250"]
        reveal(add, in: app)
        add.tap()
        XCTAssertEqual(app.buttons["waterPlan"].value as? String, "1500 mL")
        app.buttons["waterMenu"].tap()
        app.buttons["增加 500 mL"].tap()
        XCTAssertEqual(app.buttons["waterPlan"].value as? String, "2000 mL")
        app.buttons["waterMenu"].tap()
        app.buttons["撤销上次饮水"].tap()
        XCTAssertEqual(app.buttons["waterPlan"].value as? String, "1500 mL")
        if !goal.isHittable { app.swipeDown() }
        XCTAssertTrue(goal.label.contains("926"))
        goal.tap()
        app.buttons["清除目标"].tap()
        XCTAssertTrue(goal.waitForExistence(timeout: 4))
        XCTAssertEqual(goal.value as? String, "未设置目标")
    }

    func testTextEntryAndCameraCancellation() {
        let app = start()
        XCTAssertFalse(app.buttons["mealManual"].exists)
        XCTAssertFalse(app.buttons["mealPhoto"].exists)
        let record = app.buttons["recordMeal"]
        XCTAssertEqual(record.label, "记录")
        record.tap()
        let save = app.buttons["confirmMeal"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        XCTAssertFalse(save.isEnabled)
        XCTAssertTrue(app.buttons["selectMealPhotos"].exists)
        XCTAssertFalse(app.textFields["food.能量"].exists)
        capture(app, "food-photo")
        #if targetEnvironment(simulator)
        app.buttons["takeMealPhoto"].tap()
        XCTAssertTrue(app.alerts["无法使用相机"].waitForExistence(timeout: 4))
        app.alerts.buttons.firstMatch.tap()
        #endif
        let text = app.descendants(matching: .any)["mealName"].firstMatch
        text.tap()
        app.typeText("Tea and toast")
        XCTAssertTrue(save.isEnabled)
        app.buttons["closeFood"].tap()
        XCTAssertTrue(record.waitForExistence(timeout: 5))
        let note = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "Tea and toast")).firstMatch
        XCTAssertFalse(note.exists)
        record.tap()
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        text.tap()
        app.typeText("Tea and toast")
        save.tap()
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["intakeGoal"].label.contains("926"))
        note.tap()
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        XCTAssertEqual(text.value as? String, "Tea and toast")
    }

    func testHydrationPlanLinksToHome() {
        let app = start()
        let water = app.buttons["waterPlan"]
        water.tap()
        let goal = app.textFields["waterGoal"]
        XCTAssertTrue(goal.waitForExistence(timeout: 5))
        let remove = app.buttons.matching(identifier: "removeWaterTime")
        let original = remove.count
        XCTAssertGreaterThan(original, 0)
        remove.firstMatch.tap()
        XCTAssertEqual(remove.count, original - 1)
        let add = app.buttons["addWaterTime"]
        reveal(add, in: app)
        add.tap()
        XCTAssertEqual(remove.count, original)
        if !goal.isHittable { app.swipeDown() }
        capture(app, "water-schedule")
        goal.doubleTap()
        app.typeText("1500")
        XCTAssertEqual(goal.value as? String, "1500")
        app.buttons["saveWaterPlan"].tap()
        XCTAssertTrue(water.waitForExistence(timeout: 5))
        app.buttons["water250"].tap()
        app.tabBars.buttons["运动"].tap()
        let line = app.descendants(matching: .any)["homeWater"]
        XCTAssertTrue(line.waitForExistence(timeout: 5))
        XCTAssertTrue(line.label.contains("目标1500毫升"))
        XCTAssertTrue(line.label.contains("今日达标"))
        app.tabBars.buttons["健康"].tap()
        app.buttons["waterMenu"].tap()
        app.buttons["撤销上次饮水"].tap()
        app.tabBars.buttons["运动"].tap()
        XCTAssertTrue(line.label.contains("还剩250毫升"))
    }

    func testRecipeConfirmationAndDeletion() {
        let app = start()
        let recipe = app.buttons["mealRecommendation"]
        reveal(recipe, in: app)
        recipe.tap()
        let record = app.buttons["recordRecipe"]
        XCTAssertTrue(record.waitForExistence(timeout: 5))
        record.tap()
        let confirm = app.buttons["confirmMeal"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        capture(app, "food-review")
        XCTAssertTrue(confirm.isEnabled)
        confirm.tap()
        XCTAssertTrue(app.staticTexts["已记入今天"].waitForExistence(timeout: 5))
        app.buttons["closeFood"].tap()
        let goal = app.buttons["intakeGoal"]
        XCTAssertTrue(goal.waitForExistence(timeout: 5))
        XCTAssertTrue(goal.label.contains("1447"))
        let dinner = app.buttons["logged.dn_01_salmon_quinoa_asparagus"]
        reveal(dinner, in: app)
        dinner.tap()
        let remove = app.buttons["删除记录"]
        reveal(remove, in: app)
        remove.tap()
        app.alerts.buttons["取消"].tap()
        remove.tap()
        app.alerts.buttons["删除"].tap()
        XCTAssertTrue(goal.waitForExistence(timeout: 4))
        XCTAssertTrue(goal.label.contains("926"))
    }

    func testRecipePlanningAndShopping() {
        let app = start()
        let recipe = app.buttons["mealRecommendation"]
        reveal(recipe, in: app)
        XCTAssertTrue(recipe.label.contains("含鱼类"))
        recipe.tap()
        let plan = app.buttons["planRecipe"]
        XCTAssertTrue(plan.waitForExistence(timeout: 5))
        capture(app, "food-recipe")
        plan.tap()
        let save = app.buttons["confirmSchedule"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        app.buttons["scheduledServings-Increment"].tap()
        save.tap()
        XCTAssertTrue(app.staticTexts["已加入排餐"].waitForExistence(timeout: 5))
        app.buttons["closeFood"].tap()
        let goal = app.buttons["intakeGoal"]
        if !goal.isHittable { app.swipeDown() }
        XCTAssertTrue(goal.label.contains("926"))
        app.buttons["mealPlanner"].tap()
        XCTAssertTrue(app.navigationBars["一周排餐"].waitForExistence(timeout: 4))
        capture(app, "food-plan")
        app.buttons["closeFood"].tap()
        app.buttons["shopping"].tap()
        let salmon = app.buttons["buy.三文鱼柳.raw"]
        XCTAssertTrue(salmon.waitForExistence(timeout: 4))
        XCTAssertTrue(salmon.label.contains("300"))
        salmon.tap()
        XCTAssertTrue(salmon.isSelected)
        capture(app, "food-basket")
    }

    func testManualRecordCanBeCorrectedAcrossTabs() {
        let app = start()
        app.buttons["recordMeal"].tap()
        let confirm = app.buttons["confirmMeal"]
        let name = app.descendants(matching: .any)["mealName"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 4))
        name.tap()
        app.typeText("Lunch")
        let nutrients = app.buttons["showNutrients"]
        reveal(nutrients, in: app)
        nutrients.tap()
        let calories = app.textFields["food.能量"]
        reveal(calories, in: app)
        calories.tap()
        app.typeText("100")
        XCTAssertTrue(confirm.isEnabled)
        confirm.tap()
        XCTAssertTrue(app.buttons["intakeGoal"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["intakeGoal"].label.contains("1026"))
        app.openProfile()
        let link = app.buttons["饮食记录"]
        reveal(link, in: app)
        link.tap()
        let record = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "Lunch")).firstMatch
        reveal(record, in: app)
        record.tap()
        XCTAssertTrue(calories.waitForExistence(timeout: 4))
        reveal(calories, in: app)
        calories.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).doubleTap()
        app.typeText("150")
        XCTAssertEqual(calories.value as? String, "150")
        confirm.tap()
        XCTAssertTrue(app.buttons["intakeGoal"].waitForExistence(timeout: 4))
        app.navigationBars.buttons.firstMatch.tap()
        app.closeProfile()
        app.tabBars.buttons["健康"].tap()
        let result = app.buttons["intakeGoal"].label
        XCTAssertTrue(result.contains("1076"), result)
    }

    func testFiltersKeepMealsAndChangeSuggestions() {
        let app = start()
        let filters = app.buttons["foodFilters"]
        reveal(filters, in: app)
        filters.tap()
        let toggle = app.switches["exclude.shellfish"].firstMatch
        reveal(toggle, in: app)
        (toggle.switches.firstMatch.exists ? toggle.switches.firstMatch : toggle).tap()
        app.buttons["closeFood"].tap()
        let suggestion = app.buttons["mealRecommendation"]
        XCTAssertTrue(suggestion.waitForExistence(timeout: 4))
        XCTAssertFalse(suggestion.label.contains("三文鱼"))
        XCTAssertTrue(app.buttons["intakeGoal"].label.contains("926"))
        app.buttons["catalog"].tap()
        XCTAssertTrue(app.navigationBars["菜谱库"].waitForExistence(timeout: 4))
        capture(app, "food-library")
    }
}
