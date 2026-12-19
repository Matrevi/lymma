import XCTest

final class LaunchTests: XCTestCase {
    @MainActor private func openHistory(_ app: XCUIApplication) {
        XCTAssertTrue(app.tabBars.buttons["社交"].waitForExistence(timeout: 10))
        app.openProfile()
        let history = app.buttons["profileHistory"]
        XCTAssertTrue(history.waitForExistence(timeout: 5))
        history.tap()
    }

    @MainActor private func openManual(_ app: XCUIApplication, item: String = "manual.curl") {
        XCTAssertTrue(app.tabBars.buttons["健康"].waitForExistence(timeout: 12))
        app.openHealthTools()
        app.buttons["startManual"].tap()
        app.buttons[item].tap()
        XCTAssertTrue(app.textFields["reps"].waitForExistence(timeout: 5))
    }

    @MainActor func testPreviewDoesNotWriteAfterRelaunch() {
        let app = XCUIApplication()
        app.launchArguments = ["-test-journal", UUID().uuidString, "-test-signed-in"]
        app.launch()
        openManual(app)
        XCTAssertTrue(app.staticTexts["哑铃弯举"].exists)
        XCTAssertFalse(app.buttons["saveSet"].exists)
        app.buttons["finishPreview"].tap()
        XCTAssertTrue(app.buttons["startManual"].waitForExistence(timeout: 5))
        app.tabBars.buttons["运动"].tap()
        XCTAssertFalse(app.staticTexts["savedSet"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["weeklyProgress"].label.contains("已训练0天"))
        app.terminate()
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["weeklyProgress"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any)["weeklyProgress"].label.contains("已训练0天"))
        openHistory(app)
        XCTAssertTrue(app.staticTexts["暂无本机记录"].waitForExistence(timeout: 5))
    }

    @MainActor func testManualSetSurvivesRelaunch() {
        let app = XCUIApplication()
        app.launchArguments = ["-test-journal", UUID().uuidString, "-test-signed-in"]
        app.launch()
        openManual(app, item: "manual.journal")
        app.buttons["saveSet"].tap()
        XCTAssertTrue(app.staticTexts["savedSet"].waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        let week = app.descendants(matching: .any)["weeklyProgress"]
        XCTAssertTrue(week.waitForExistence(timeout: 10))
        XCTAssertTrue(week.label.contains("已训练1天"))
        XCTAssertEqual(app.descendants(matching: .any)["energyReading"].label, "今日消耗暂无读数")
        openHistory(app)
        let record = app.staticTexts["historySet"]
        XCTAssertTrue(record.waitForExistence(timeout: 5))
        let row = app.cells.containing(.staticText, identifier: "historySet").firstMatch
        row.swipeLeft()
        app.buttons["removeSet"].tap()
        app.alerts.buttons["取消"].tap()
        XCTAssertTrue(record.waitForExistence(timeout: 5))
        row.swipeLeft()
        app.buttons["removeSet"].tap()
        app.alerts.buttons["删除"].tap()
        XCTAssertTrue(app.staticTexts["暂无本机记录"].waitForExistence(timeout: 5))
        XCTAssertTrue(record.waitForNonExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["profileHistory"].waitForExistence(timeout: 5))
        app.closeProfile()
        app.tabBars.buttons["运动"].tap()
        XCTAssertTrue(week.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["savedSet"].exists)
        XCTAssertTrue(week.label.contains("已训练0天"))
        XCTAssertEqual(app.descendants(matching: .any)["energyReading"].label, "今日消耗暂无读数")
        app.terminate()
        app.launch()
        openHistory(app)
        XCTAssertTrue(app.staticTexts["暂无本机记录"].waitForExistence(timeout: 5))
    }

    @MainActor func testZeroAndDiscardDoNotSave() {
        let app = XCUIApplication()
        app.launchArguments = ["-test-journal", UUID().uuidString, "-test-signed-in"]
        app.launch()
        openManual(app, item: "manual.jack")
        let field = app.textFields["reps"]
        for _ in 0..<8 { app.buttons["decrement"].tap() }
        XCTAssertEqual(field.value as? String, "0")
        XCTAssertFalse(app.buttons["finishPreview"].isEnabled)
        app.buttons["取消"].tap()
        app.buttons["放弃记录"].tap()
        XCTAssertTrue(app.buttons["startManual"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["savedSet"].exists)
    }

    @MainActor func testFailedSaveRetainsCorrection() {
        let app = XCUIApplication()
        app.launchArguments = ["-test-review", "-test-signed-in"]
        app.launch()
        openManual(app, item: "manual.journal")
        app.buttons["increment"].tap()
        app.buttons["saveSet"].tap()
        XCTAssertTrue(app.staticTexts["saveError"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["reps"].value as? String, "8")
        app.buttons["saveSet"].tap()
        XCTAssertTrue(app.staticTexts["savedSet"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts.matching(identifier: "savedSet").count, 1)
        openHistory(app)
        let record = app.staticTexts["historySet"]
        XCTAssertTrue(record.waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts.matching(identifier: "historySet").count, 1)
        XCTAssertTrue(record.label.contains("8"))
    }
}
