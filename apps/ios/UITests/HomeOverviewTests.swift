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
        XCTAssertFalse(app.staticTexts["站姿提踵"].exists)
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

    @MainActor func testDateAndWeatherAreReadOnlyAndHistoryIsInProfile() {
        let app = launch()
        let date = app.staticTexts["homeDate"]
        XCTAssertTrue(date.waitForExistence(timeout: 4))
        let brand = app.images["homeBrand"]
        XCTAssertTrue(brand.exists)
        XCTAssertEqual(brand.label, "Lymma")
        XCTAssertGreaterThan(brand.frame.height, 24)
        XCTAssertLessThanOrEqual(brand.frame.maxX, date.frame.minX)
        XCTAssertEqual(brand.frame.midY, date.frame.midY, accuracy: 2)
        XCTAssertFalse(app.buttons["homeBrand"].exists)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 EEE"
        XCTAssertEqual(date.label, formatter.string(from: .now))
        XCTAssertGreaterThan(date.frame.midX, app.frame.midX)
        XCTAssertFalse(app.buttons["homeDate"].exists)
        XCTAssertFalse(app.buttons["history"].exists)
        XCTAssertFalse(app.buttons["训练记录"].exists)
        let weather = app.descendants(matching: .any)["todayWeather"]
        XCTAssertTrue(weather.waitForExistence(timeout: 4))
        XCTAssertEqual(weather.label, "晴，18 摄氏度")
        XCTAssertFalse(app.buttons["todayWeather"].exists)
        XCTAssertFalse(app.buttons["手动记录"].exists)
        XCTAssertFalse(app.buttons["startManual"].exists)
        let start = app.buttons["startWorkout"]
        XCTAssertLessThan(weather.frame.maxX, app.frame.midX)
        XCTAssertLessThan(start.frame.maxX, app.frame.midX)
        XCTAssertLessThan(weather.frame.maxY, start.frame.minY)
        weather.tap()
        XCTAssertFalse(app.sheets.firstMatch.exists)
        XCTAssertFalse(app.sliders.firstMatch.exists)
        app.tabBars.buttons["我的"].tap()
        app.buttons["profileHistory"].tap()
        XCTAssertTrue(app.staticTexts["暂无本机记录"].waitForExistence(timeout: 4))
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
