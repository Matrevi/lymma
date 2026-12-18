import XCTest

final class LaunchTests: XCTestCase {
    @MainActor func testTimerAndEndConfirmation() {
        let app = XCUIApplication()
        app.launchArguments = ["-test-foreground-timer"]
        app.launch()

        let start = app.buttons["startTimer"]
        XCTAssertTrue(start.waitForExistence(timeout: 15))
        XCTAssertFalse(app.alerts.firstMatch.exists)

        start.tap()

        let pause = app.buttons["pauseTimer"]
        XCTAssertTrue(pause.waitForExistence(timeout: 5))
        pause.tap()

        let end = app.buttons["endTimer"]
        XCTAssertTrue(end.waitForExistence(timeout: 4))
        end.tap()

        let cancel = app.buttons["cancelEnd"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 4))
        cancel.tap()

        let resume = app.buttons["resumeTimer"]
        XCTAssertTrue(resume.waitForExistence(timeout: 4))
        resume.tap()

        XCTAssertTrue(pause.waitForExistence(timeout: 4))
        end.tap()

        let confirm = app.buttons["confirmEnd"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 4))
        confirm.tap()

        XCTAssertTrue(start.waitForExistence(timeout: 5))
    }

    @MainActor func testStrengthSavedAndDismiss() {
        let app = XCUIApplication()
        app.launchArguments = ["-test-watch-stub"]
        app.launch()

        let start = app.buttons["startTimer"]
        XCTAssertTrue(start.waitForExistence(timeout: 15))
        XCTAssertFalse(app.alerts.firstMatch.exists)

        start.tap()

        let pause = app.buttons["pauseTimer"]
        XCTAssertTrue(pause.waitForExistence(timeout: 5))
        pause.tap()

        let resume = app.buttons["resumeTimer"]
        XCTAssertTrue(resume.waitForExistence(timeout: 4))
        resume.tap()

        let end = app.buttons["endTimer"]
        XCTAssertTrue(end.waitForExistence(timeout: 4))
        end.tap()

        let confirm = app.buttons["confirmEnd"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 4))
        confirm.tap()

        XCTAssertTrue(app.staticTexts["已存到 Apple 健康"].waitForExistence(timeout: 5))

        let done = app.buttons["doneSaved"]
        XCTAssertTrue(done.waitForExistence(timeout: 4))
        done.tap()

        XCTAssertTrue(start.waitForExistence(timeout: 5))
    }

    @MainActor func testDeniedHealthFallbackNotice() {
        let app = XCUIApplication()
        app.launchArguments = ["-test-watch-stub-denied"]
        app.launch()

        let start = app.buttons["startTimer"]
        XCTAssertTrue(start.waitForExistence(timeout: 15))
        XCTAssertFalse(app.alerts.firstMatch.exists)

        start.tap()

        XCTAssertTrue(app.staticTexts["未获健康写入权限，可在 iPhone 手记一组"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["已存到 Apple 健康"].exists)

        let dismiss = app.buttons["dismissFailed"]
        XCTAssertTrue(dismiss.waitForExistence(timeout: 4))
        dismiss.tap()

        XCTAssertTrue(start.waitForExistence(timeout: 5))
    }

    @MainActor func testCardioSelectionStartAndSave() {
        let app = XCUIApplication()
        app.launchArguments = ["-test-watch-stub"]
        app.launch()

        let running = app.buttons["activity_running"]
        XCTAssertTrue(running.waitForExistence(timeout: 15))
        XCTAssertFalse(app.alerts.firstMatch.exists)
        running.tap()

        let start = app.buttons["startTimer"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()

        let pause = app.buttons["pauseTimer"]
        XCTAssertTrue(pause.waitForExistence(timeout: 5))
        pause.tap()

        let end = app.buttons["endTimer"]
        XCTAssertTrue(end.waitForExistence(timeout: 4))
        end.tap()

        let confirm = app.buttons["confirmEnd"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 4))
        confirm.tap()

        XCTAssertTrue(app.staticTexts["已存到 Apple 健康"].waitForExistence(timeout: 5))

        let done = app.buttons["doneSaved"]
        XCTAssertTrue(done.waitForExistence(timeout: 4))
        done.tap()

        XCTAssertTrue(start.waitForExistence(timeout: 5))
    }
}
