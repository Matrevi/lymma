import XCTest

final class LaunchTests: XCTestCase {
    @MainActor func testTimerAndEndConfirmation() {
        let app = XCUIApplication()
        app.launch()
        let start = app.buttons["startTimer"]
        XCTAssertTrue(start.waitForExistence(timeout: 15))
        XCTAssertFalse(app.alerts.firstMatch.exists)
        start.tap()
        app.buttons["pauseTimer"].tap()
        app.buttons["endTimer"].tap()
        app.buttons["cancelEnd"].tap()
        XCTAssertTrue(app.buttons["resumeTimer"].waitForExistence(timeout: 4))
        app.buttons["endTimer"].tap()
        app.buttons["confirmEnd"].tap()
        XCTAssertTrue(start.waitForExistence(timeout: 5))
    }
}
