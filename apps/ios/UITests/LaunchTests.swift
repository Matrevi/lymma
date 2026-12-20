import XCTest

final class LaunchTests: XCTestCase {
    @MainActor private func openHistory(_ app: XCUIApplication) {
        XCTAssertTrue(app.tabBars.buttons["社交"].waitForExistence(timeout: 10))
        app.openProfile()
        let history = app.buttons["profileHistory"]
        XCTAssertTrue(history.waitForExistence(timeout: 5))
        history.tap()
    }

    @MainActor private func openSyntheticCamera(_ app: XCUIApplication) {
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
        XCTAssertTrue(app.staticTexts["1 次"].waitForExistence(timeout: 5))
    }

    @MainActor func testEndWorkoutReviewsLastSet() {
        let app = XCUIApplication()
        app.launchArguments = ["-test-journal", UUID().uuidString, "-test-signed-in"]
        openSyntheticCamera(app)
        XCTAssertFalse(app.buttons["退出计次"].exists)
        openWorkoutEndDialog(app)
        let cancel = app.buttons["继续运动"].firstMatch
        XCTAssertTrue(cancel.wait(for: \.isHittable, toEqual: true, timeout: 5))
        cancel.tap()
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["1 次"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["reviewCameraSet"].wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertFalse(app.textFields["reps"].exists)
        openWorkoutEndDialog(app)
        confirmWorkoutEnd(app)
        let reps = app.textFields["reps"]
        XCTAssertTrue(reps.waitForExistence(timeout: 5))
        XCTAssertEqual(reps.value as? String, "1")
        XCTAssertTrue(app.navigationBars["核对最后一组"].exists)
        XCTAssertFalse(app.buttons["继续本组"].exists)
        app.buttons["saveSet"].tap()
        XCTAssertTrue(reps.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["endWorkout"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["startWorkout"].wait(for: \.isHittable, toEqual: true, timeout: 5))
    }

    @MainActor func testEndWorkoutFromReviewKeepsEditedCount() {
        let app = XCUIApplication()
        app.launchArguments = ["-test-journal", UUID().uuidString, "-test-signed-in"]
        openSyntheticCamera(app)
        app.buttons["reviewCameraSet"].tap()
        let reps = app.textFields["reps"]
        XCTAssertTrue(reps.waitForExistence(timeout: 5))
        app.buttons["increment"].tap()
        XCTAssertEqual(reps.value as? String, "2")
        let end = app.navigationBars.buttons["endWorkout"]
        XCTAssertTrue(end.wait(for: \.isHittable, toEqual: true, timeout: 5))
        end.tap()
        confirmWorkoutEnd(app)
        XCTAssertTrue(end.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars["核对最后一组"].exists)
        XCTAssertFalse(app.buttons["继续本组"].exists)
        XCTAssertEqual(reps.value as? String, "2")
        app.buttons["saveSet"].tap()
        XCTAssertTrue(reps.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["startWorkout"].wait(for: \.isHittable, toEqual: true, timeout: 5))
    }

    @MainActor private func openWorkoutEndDialog(_ app: XCUIApplication) {
        let end = app.buttons["endWorkout"]
        XCTAssertTrue(end.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertEqual(end.label, "结束运动")
        XCTAssertGreaterThanOrEqual(end.frame.width, 44)
        XCTAssertGreaterThanOrEqual(end.frame.height, 44)
        XCTAssertLessThan(end.frame.width, app.frame.width / 2)
        end.tap()
    }

    @MainActor private func confirmWorkoutEnd(_ app: XCUIApplication) {
        XCTAssertTrue(app.staticTexts["结束这次运动？"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["继续运动"].exists)
        let action = app.buttons["confirmEndWorkout"]
        let confirm = action.waitForExistence(timeout: 2) ? action : app.sheets.buttons["结束运动"].firstMatch
        XCTAssertTrue(confirm.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertFalse(app.buttons["finishCameraOnly"].exists)
        confirm.tap()
    }

    @MainActor private func openCameraReview(_ app: XCUIApplication) {
        openSyntheticCamera(app)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Lymma-AutomaticCamera"
        shot.lifetime = .keepAlways
        add(shot)
        app.buttons["reviewCameraSet"].tap()
        XCTAssertTrue(app.textFields["reps"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["reps"].value as? String, "1")
    }

    @MainActor private func closeCamera(_ app: XCUIApplication) {
        openWorkoutEndDialog(app)
        confirmWorkoutEnd(app)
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
