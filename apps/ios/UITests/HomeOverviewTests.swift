import XCTest

final class HomeOverviewUITests: XCTestCase {
    @MainActor private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-test-journal", UUID().uuidString, "-AppleLanguages", "(zh-Hans)"]
        app.launch()
        XCTAssertTrue(app.buttons["energyReading"].waitForExistence(timeout: 12))
        return app
    }

    @MainActor private func replaceNumber(_ app: XCUIApplication, field: XCUIElement, with digits: String) {
        field.tap()
        app.buttons[field.identifier + ".clear"].tap()
        field.typeText(digits)
        XCTAssertEqual(field.value as? String, digits)
    }

    @MainActor func testEnergyAndPlanGoals() {
        let app = launch()
        XCTAssertFalse(app.staticTexts["徒手深蹲"].exists)
        XCTAssertFalse(app.staticTexts["示例"].exists)
        let reading = app.buttons["energyReading"]
        XCTAssertTrue(reading.label.contains("目标500大卡"))
        app.buttons["editGoal"].tap()
        let field = app.textFields["calorieGoal"]
        XCTAssertTrue(field.waitForExistence(timeout: 6))
        replaceNumber(app, field: field, with: "670")
        app.buttons["五分化"].tap()
        app.buttons["applyGoals"].tap()
        XCTAssertTrue(app.buttons["weekGoals"].waitForExistence(timeout: 5))
        app.tabBars.buttons["首页"].tap()
        XCTAssertTrue(reading.waitForExistence(timeout: 5))
        XCTAssertTrue(reading.label.contains("目标670大卡"))
        XCTAssertTrue(app.buttons["weeklyProgress"].label.contains("五分化"))
        reading.tap()
        let amount = app.textFields["calorieReading"]
        XCTAssertTrue(amount.waitForExistence(timeout: 4))
        replaceNumber(app, field: amount, with: "0")
        app.buttons["applyReading"].tap()
        XCTAssertTrue(reading.waitForExistence(timeout: 5))
        XCTAssertTrue(reading.label.contains("已消耗0大卡"))
    }

    @MainActor func testWeatherAndCancellation() {
        let app = launch()
        let weather = app.buttons["todayWeather"]
        XCTAssertTrue(weather.label.contains("薄长袖"))
        weather.tap()
        app.buttons["skyPicker"].tap()
        app.buttons["下雨"].tap()
        app.buttons["取消"].tap()
        XCTAssertTrue(weather.waitForExistence(timeout: 4))
        XCTAssertTrue(weather.label.contains("薄长袖"))
        weather.tap()
        app.buttons["skyPicker"].tap()
        app.buttons["下雨"].tap()
        app.buttons["applyWeather"].tap()
        XCTAssertTrue(weather.waitForExistence(timeout: 4))
        XCTAssertTrue(weather.label.contains("室内"))
    }

    @MainActor func testChooseTodayAndOpenOneOfSeveralExercises() {
        let app = launch()
        app.buttons["weeklyProgress"].tap()
        app.buttons["weekGoals"].tap()
        app.buttons["startingFocus"].tap()
        app.buttons["胸肩"].tap()
        app.buttons["applyGoals"].tap()
        XCTAssertTrue(app.buttons["weekGoals"].waitForExistence(timeout: 5))
        app.tabBars.buttons["首页"].tap()
        XCTAssertTrue(app.buttons["weeklyProgress"].label.contains("胸肩"))
        XCTAssertFalse(app.staticTexts["哑铃侧平举"].exists)
        app.buttons["startWorkout"].tap()
        app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "哑铃侧平举")).firstMatch.tap()
        XCTAssertTrue(app.navigationBars["动作准备"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["哑铃侧平举"].exists)
    }
}
