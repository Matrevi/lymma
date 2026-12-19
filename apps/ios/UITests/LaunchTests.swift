import XCTest

final class LaunchTests: XCTestCase {
    @MainActor private func openHistory(_ app: XCUIApplication) {
        XCTAssertTrue(app.tabBars.buttons["社交"].waitForExistence(timeout: 10))
        app.openProfile()
        let history = app.buttons["profileHistory"]
        XCTAssertTrue(history.waitForExistence(timeout: 5))
        history.tap()
    }

    @MainActor private func openCameraReview(_ app: XCUIApplication) {
        continueAfterFailure = false
        app.launchArguments += ["-test-synthetic-pose", "-AppleLanguages", "(zh-Hans)"]
        app.launch()
        let start = app.buttons["startWorkout"]
        XCTAssertTrue(start.waitForExistence(timeout: 12))
        start.tap()
        let training = app.buttons["开始训练"]
        XCTAssertTrue(training.waitForExistence(timeout: 5))
        training.tap()
        XCTAssertTrue(app.staticTexts["徒手深蹲"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["1 次"].exists)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Lymma-AutomaticCamera"
        shot.lifetime = .keepAlways
        add(shot)
        app.buttons["reviewCameraSet"].tap()
        XCTAssertTrue(app.textFields["reps"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["reps"].value as? String, "1")
    }

    @MainActor private func closeCamera(_ app: XCUIApplication) {
        let exit = app.buttons["退出计次"]
        XCTAssertTrue(exit.wait(for: \.isHittable, toEqual: true, timeout: 5))
        exit.tap()
        XCTAssertTrue(app.buttons["startWorkout"].wait(for: \.isHittable, toEqual: true, timeout: 5))
    }

    @MainActor func testResumeAndDiscardDoNotWriteAfterRelaunch() {
        let app = XCUIApplication()
        app.launchArguments = ["-test-journal", UUID().uuidString, "-test-signed-in"]
        openCameraReview(app)
        app.buttons["继续本组"].tap()
        let review = app.buttons["reviewCameraSet"]
        XCTAssertTrue(review.wait(for: \.isHittable, toEqual: true, timeout: 5))
        review.tap()
        XCTAssertTrue(app.textFields["reps"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["reps"].value as? String, "1")
        app.buttons["取消"].tap()
        app.buttons["放弃记录"].tap()
        closeCamera(app)
        app.terminate()
        app.launch()
        openHistory(app)
        XCTAssertTrue(app.staticTexts["暂无本机记录"].waitForExistence(timeout: 5))
    }

    @MainActor func testRecognizedSetSurvivesRelaunch() {
        let app = XCUIApplication()
        app.launchArguments = ["-test-journal", UUID().uuidString, "-test-signed-in"]
        openCameraReview(app)
        app.buttons["saveSet"].tap()
        XCTAssertTrue(app.staticTexts["cameraSaved"].waitForExistence(timeout: 5))
        closeCamera(app)
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["mochi.write"].waitForExistence(timeout: 10))
        app.tabBars.buttons["健康"].tap()
        XCTAssertEqual(app.buttons["healthTraining"].value as? String, "暂无读数")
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
        XCTAssertTrue(app.buttons["mochi.write"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["savedSet"].exists)
        app.tabBars.buttons["健康"].tap()
        XCTAssertEqual(app.buttons["healthTraining"].value as? String, "暂无读数")
        app.terminate()
        app.launch()
        openHistory(app)
        XCTAssertTrue(app.staticTexts["暂无本机记录"].waitForExistence(timeout: 5))
    }

    @MainActor func testZeroAndDiscardDoNotSave() {
        let app = XCUIApplication()
        app.launchArguments = ["-test-journal", UUID().uuidString, "-test-signed-in"]
        openCameraReview(app)
        let field = app.textFields["reps"]
        app.buttons["decrement"].tap()
        XCTAssertEqual(field.value as? String, "0")
        XCTAssertFalse(app.buttons["saveSet"].isEnabled)
        app.buttons["取消"].tap()
        app.buttons["放弃记录"].tap()
        closeCamera(app)
        XCTAssertFalse(app.staticTexts["savedSet"].exists)
    }

    @MainActor func testFailedSaveRetainsCorrection() {
        let app = XCUIApplication()
        app.launchArguments = ["-test-review", "-test-signed-in"]
        openCameraReview(app)
        app.buttons["increment"].tap()
        app.buttons["saveSet"].tap()
        XCTAssertTrue(app.staticTexts["saveError"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["reps"].value as? String, "2")
        app.buttons["saveSet"].tap()
        XCTAssertTrue(app.staticTexts["cameraSaved"].waitForExistence(timeout: 5))
        closeCamera(app)
        openHistory(app)
        let record = app.staticTexts["historySet"]
        XCTAssertTrue(record.waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts.matching(identifier: "historySet").count, 1)
        XCTAssertTrue(record.label.contains("2"))
    }
}
