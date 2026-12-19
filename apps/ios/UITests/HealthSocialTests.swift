import XCTest

@MainActor final class HealthSocialTests: XCTestCase {
    private func launch(preview: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-test-journal", UUID().uuidString, "-test-signed-in", "-AppleLanguages", "(zh-Hans)"]
        if preview { app.launchArguments.append("-preview-content") }
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["健康"].waitForExistence(timeout: 12))
        return app
    }

    private func capture(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Lymma-V3-" + name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testQuickRecordAndMealDiary() {
        let app = launch(preview: false)
        app.tabBars.buttons["健康"].tap()
        let record = app.buttons["healthLog"]
        XCTAssertTrue(record.waitForExistence(timeout: 5))
        let water = app.buttons["healthWater"]
        XCTAssertEqual(water.value as? String, "0 毫升")
        capture(app, "empty-health")
        record.tap()
        app.buttons["healthWater250"].tap()
        XCTAssertEqual(water.value as? String, "250 毫升")
        record.tap()
        app.buttons["撤销上次饮水"].tap()
        XCTAssertEqual(water.value as? String, "0 毫升")
        record.tap()
        app.buttons["healthAddMeal"].tap()
        let name = app.descendants(matching: .any)["mealName"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        app.typeText("Pear")
        app.buttons["confirmMeal"].tap()
        XCTAssertTrue(app.staticTexts["暂无训练记录"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Pear")).firstMatch.exists)
        let food = app.buttons["healthNutrition"]
        XCTAssertTrue(food.waitForExistence(timeout: 4))
        XCTAssertEqual(food.value as? String, "暂无读数")
        food.tap()
        let note = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "Pear")).firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 5))
    }

    func testFitnessAnalysisPreservesSelectedDay() {
        let app = launch(preview: false)
        app.tabBars.buttons["健康"].tap()
        let monday = app.buttons["healthDay.0"]
        XCTAssertTrue(monday.waitForExistence(timeout: 5))
        monday.tap()
        app.buttons["healthAnalysis"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["analysisEmpty"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["demoPlay"].exists)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(monday.waitForExistence(timeout: 5))
        XCTAssertTrue(monday.isSelected)
    }

    func testSharedDateRecordsAndTrends() {
        let app = launch()
        XCTAssertEqual(app.tabBars.buttons.allElementsBoundByIndex.map(\.label), ["运动", "健康", "社交"])
        app.tabBars.buttons["健康"].tap()
        let month = app.buttons["healthMonth"]
        XCTAssertTrue(month.waitForExistence(timeout: 5))
        let water = app.buttons["healthWater"]
        XCTAssertEqual(water.value as? String, "1250 毫升")
        capture(app, "health")
        let first = app.buttons["healthDay.0"]
        let other = first.isSelected ? app.buttons["healthDay.1"] : first
        other.tap()
        XCTAssertTrue(other.isSelected)
        XCTAssertFalse(app.buttons["healthLog"].exists)
        app.buttons["healthToday"].tap()
        app.buttons["healthLog"].tap()
        XCTAssertTrue(app.buttons["healthWater250"].waitForExistence(timeout: 4))
        capture(app, "record")
        app.buttons["healthWater250"].tap()
        XCTAssertEqual(water.value as? String, "1500 毫升")
        month.tap()
        XCTAssertTrue(app.buttons["chooseMonth"].waitForExistence(timeout: 5))
        capture(app, "calendar")
        app.buttons["previousMonth"].tap()
        app.buttons["calendarDay.2"].tap()
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["healthToday"].waitForExistence(timeout: 5))
        XCTAssertTrue((month.value as? String)?.hasSuffix("月2日") == true)
        app.buttons["healthToday"].tap()
        let trends = app.buttons["healthTrends"]
        if !trends.isHittable { app.swipeUp() }
        trends.tap()
        XCTAssertTrue(app.buttons["healthRow.6"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["healthRow.6"].label.contains("1500 毫升"))
        capture(app, "trends")
        app.buttons["healthRow.5"].tap()
        XCTAssertTrue(app.buttons["healthRow.5"].wait(for: \.isSelected, toEqual: true, timeout: 3))
        app.buttons["30 天"].tap()
        XCTAssertTrue(app.buttons["healthRow.29"].waitForExistence(timeout: 4))
        app.buttons["90 天"].tap()
        XCTAssertTrue(app.buttons["healthRow.89"].waitForExistence(timeout: 4))
    }

    func testAvatarSelectionAndSocialReturn() {
        let app = launch()
        app.tabBars.buttons["社交"].tap()
        XCTAssertTrue(app.buttons["socialProfile"].waitForExistence(timeout: 5))
        capture(app, "social")
        app.buttons["关注"].tap()
        app.openProfile()
        XCTAssertTrue(app.tabBars.firstMatch.waitForNonExistence(timeout: 4))
        let photo = app.buttons["profileIdentity"]
        XCTAssertTrue(photo.waitForExistence(timeout: 5))
        photo.tap()
        let picker = app.buttons["choosePresetAvatar"]
        XCTAssertTrue(picker.waitForExistence(timeout: 4))
        capture(app, "avatar")
        picker.tap()
        let mochi = app.buttons["presetAvatar.0"]
        XCTAssertTrue(mochi.waitForExistence(timeout: 5))
        XCTAssertTrue(mochi.isSelected)
        let first = app.buttons["presetAvatar.1"]
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        first.tap()
        XCTAssertTrue(first.isSelected)
        capture(app, "choices")
        app.buttons["cancelAvatarPreset"].tap()
        picker.tap()
        XCTAssertTrue(mochi.wait(for: \.isSelected, toEqual: true, timeout: 5))
        XCTAssertFalse(first.isSelected)
        let last = app.buttons["presetAvatar.12"]
        if !last.isHittable { app.swipeUp() }
        last.tap()
        app.buttons["applyAvatarPreset"].tap()
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        picker.tap()
        XCTAssertTrue(last.wait(for: \.isSelected, toEqual: true, timeout: 5))
        app.buttons["cancelAvatarPreset"].tap()
        app.buttons["closeAvatar"].tap()
        XCTAssertEqual(app.buttons["profileAvatarSlot"].value as? String, "墨驰")
        capture(app, "profile")
        app.closeProfile()
        XCTAssertTrue(app.buttons["关注"].isSelected)
        capture(app, "updated")
        app.openProfile()
        photo.tap()
        picker.tap()
        mochi.tap()
        app.buttons["applyAvatarPreset"].tap()
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["avatarMore"].exists)
        picker.tap()
        XCTAssertTrue(mochi.wait(for: \.isSelected, toEqual: true, timeout: 5))
        capture(app, "mochi")
    }
}
