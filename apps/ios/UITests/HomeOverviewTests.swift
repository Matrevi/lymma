import XCTest

final class HomeOverviewUITests: XCTestCase {
    @MainActor private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-test-journal", UUID().uuidString, "-AppleLanguages", "(zh-Hans)"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["energyReading"].waitForExistence(timeout: 12))
        return app
    }

    @MainActor private func replaceNumber(_ app: XCUIApplication, field: XCUIElement, with digits: String) {
        field.tap()
        app.buttons[field.identifier + ".clear"].tap()
        field.typeText(digits)
        XCTAssertEqual(field.value as? String, digits)
    }

    @MainActor func testMochiRotationAndReturn() {
        let app = launch()
        let figure = app.descendants(matching: .any)["homeMochi"].firstMatch
        XCTAssertTrue(figure.waitForExistence(timeout: 10))
        func waitForFront() -> Bool {
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "正面"), object: figure)
            return XCTWaiter.wait(for: [ready], timeout: 20) == .completed
        }
        XCTAssertTrue(waitForFront())
        XCTAssertLessThanOrEqual(figure.frame.maxY, app.descendants(matching: .any)["energyReading"].frame.minY)
        func capture(_ label: String) {
            let image = XCTAttachment(screenshot: app.screenshot())
            image.name = "Lymma-" + label
            image.lifetime = .keepAlways
            add(image)
        }
        capture("home")
        func turn(_ fraction: CGFloat) {
            let origin = figure.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.48))
            let end = figure.coordinate(withNormalizedOffset: CGVector(dx: 0.8 - fraction, dy: 0.48))
            origin.press(forDuration: 0.15, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        turn(0.25)
        XCTAssertTrue((figure.value as? String)?.contains("侧面") == true)
        capture("mochi-side")
        app.buttons["changeCharacter"].tap()
        app.buttons["previewCharacter-1"].tap()
        app.buttons["closeCharacters"].tap()
        XCTAssertTrue(figure.waitForExistence(timeout: 5))
        XCTAssertTrue((figure.value as? String)?.contains("侧面") == true)
        turn(0.25)
        XCTAssertEqual(figure.value as? String, "背面")
        capture("mochi-back")
        figure.tap()
        XCTAssertEqual(figure.value as? String, "正面")
        XCTAssertTrue(app.buttons["startWorkout"].isHittable)
        app.tabBars.buttons["我的"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["profileAvatarSlot"].firstMatch.waitForExistence(timeout: 5))
        app.tabBars.buttons["首页"].tap()
        XCTAssertTrue(waitForFront())
    }

    @MainActor func testEnergyAndPlanGoals() {
        let app = launch()
        XCTAssertFalse(app.staticTexts["站姿提踵"].exists)
        XCTAssertFalse(app.staticTexts["示例"].exists)
        let reading = app.descendants(matching: .any)["energyReading"]
        XCTAssertTrue(reading.label.contains("目标500大卡"))
        app.tabBars.buttons["运动"].tap()
        app.buttons["周计划"].tap()
        app.buttons["weekGoals"].tap()
        let field = app.textFields["calorieGoal"]
        XCTAssertTrue(field.waitForExistence(timeout: 6))
        replaceNumber(app, field: field, with: "670")
        app.buttons["五分化"].tap()
        app.buttons["applyGoals"].tap()
        XCTAssertTrue(app.buttons["weekGoals"].waitForExistence(timeout: 5))
        app.tabBars.buttons["首页"].tap()
        XCTAssertTrue(reading.waitForExistence(timeout: 5))
        XCTAssertTrue(reading.label.contains("目标670大卡"))
        XCTAssertTrue(app.descendants(matching: .any)["weeklyProgress"].label.contains("五分化"))
        app.tabBars.buttons["运动"].tap()
        app.buttons["editEnergy"].tap()
        let amount = app.textFields["calorieReading"]
        XCTAssertTrue(amount.waitForExistence(timeout: 4))
        replaceNumber(app, field: amount, with: "0")
        app.buttons["applyReading"].tap()
        XCTAssertTrue(app.buttons["weekGoals"].waitForExistence(timeout: 5))
        app.tabBars.buttons["首页"].tap()
        XCTAssertTrue(reading.waitForExistence(timeout: 5))
        XCTAssertTrue(reading.label.contains("已消耗0大卡"))
    }

    @MainActor func testDateAndWeatherAreReadOnlyAndHistoryIsInProfile() {
        let app = launch()
        let date = app.descendants(matching: .any)["homeDate"]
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
        let energy = app.descendants(matching: .any)["energyReading"]
        let weekly = app.descendants(matching: .any)["weeklyProgress"]
        XCTAssertGreaterThan(energy.frame.minY - brand.frame.maxY, app.frame.width - 42)
        XCTAssertLessThan(energy.frame.maxX, weather.frame.minX)
        XCTAssertEqual(energy.frame.midY, weather.frame.midY, accuracy: 3)
        XCTAssertGreaterThan(start.frame.midX, app.frame.midX)
        XCTAssertLessThan(weather.frame.maxY, start.frame.minY)
        XCTAssertLessThanOrEqual(start.frame.maxY, weekly.frame.minY)
        XCTAssertTrue(weekly.isHittable)
        let water = app.descendants(matching: .any)["homeWater"]
        XCTAssertTrue(water.isHittable)
        XCTAssertFalse(app.buttons["homeWater"].exists)
        XCTAssertLessThanOrEqual(weekly.frame.maxY, water.frame.minY)
        let bottomGap = app.tabBars.firstMatch.frame.minY - water.frame.maxY
        XCTAssertGreaterThanOrEqual(bottomGap, 0)
        XCTAssertLessThanOrEqual(bottomGap, 32)
        XCTAssertFalse(app.buttons["editGoal"].exists)
        XCTAssertFalse(app.buttons["editEnergy"].exists)
        XCTAssertFalse(app.buttons["energyReading"].exists)
        XCTAssertFalse(app.buttons["weeklyProgress"].exists)
        energy.tap()
        weekly.tap()
        XCTAssertTrue(app.tabBars.buttons["首页"].isSelected)
        XCTAssertFalse(app.sheets.firstMatch.exists)
        XCTAssertFalse(app.staticTexts["67%"].exists)
        weather.tap()
        XCTAssertFalse(app.sheets.firstMatch.exists)
        XCTAssertFalse(app.sliders.firstMatch.exists)
        app.tabBars.buttons["我的"].tap()
        app.buttons["profileHistory"].tap()
        XCTAssertTrue(app.staticTexts["暂无本机记录"].waitForExistence(timeout: 4))
    }

    @MainActor func testChooseTodayAndOpenOneOfSeveralExercises() {
        let app = launch()
        app.tabBars.buttons["运动"].tap()
        app.buttons["周计划"].tap()
        app.buttons["weekGoals"].tap()
        app.buttons["startingFocus"].tap()
        app.buttons["胸肩"].tap()
        app.buttons["applyGoals"].tap()
        XCTAssertTrue(app.buttons["weekGoals"].waitForExistence(timeout: 5))
        app.tabBars.buttons["首页"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["weeklyProgress"].label.contains("胸肩"))
        XCTAssertFalse(app.staticTexts["哑铃侧平举"].exists)
        app.buttons["startWorkout"].tap()
        app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "哑铃侧平举")).firstMatch.tap()
        XCTAssertTrue(app.navigationBars["动作准备"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["哑铃侧平举"].exists)
    }
}
