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

    @MainActor func testStrengthExercisePickerAndDiagnosticsSheet() {
        let app = XCUIApplication()
        app.launchArguments = ["-test-watch-stub"]
        app.launch()

        let start = app.buttons["startTimer"]
        XCTAssertTrue(start.waitForExistence(timeout: 15))
        XCTAssertFalse(app.alerts.firstMatch.exists)

        let rowExercise = app.buttons["exercise_single_arm_dumbbell_row"]
        XCTAssertTrue(rowExercise.waitForExistence(timeout: 5))
        scrollToAndTap(rowExercise, in: app, scrollUp: true)

        let openDiagnostics = app.buttons["openDiagnostics"]
        XCTAssertTrue(openDiagnostics.waitForExistence(timeout: 5))
        scrollToAndTap(openDiagnostics, in: app, scrollUp: true)

        XCTAssertTrue(app.staticTexts["连接与传感器诊断"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["心率期触感：已禁用 (F07)"].waitForExistence(timeout: 5))

        let closeDiagnostics = app.buttons["closeDiagnostics"]
        XCTAssertTrue(closeDiagnostics.waitForExistence(timeout: 5))
        scrollToAndTap(closeDiagnostics, in: app, scrollUp: false)

        XCTAssertTrue(start.waitForExistence(timeout: 5))
        scrollToAndTap(start, in: app, scrollUp: false)

        let pause = app.buttons["pauseTimer"]
        XCTAssertTrue(pause.waitForExistence(timeout: 5))
    }

    @MainActor
    private func scrollToAndTap(_ element: XCUIElement, in app: XCUIApplication, scrollUp: Bool) {
        for _ in 0..<4 where !element.isHittable {
            if scrollUp {
                app.swipeUp()
            } else {
                app.swipeDown()
            }
        }
        element.tap()
    }
}
