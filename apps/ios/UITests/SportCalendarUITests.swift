import XCTest

final class SportCalendarUITests: XCTestCase {
    @MainActor private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-test-journal", UUID().uuidString, "-test-signed-in", "-preview-content", "-AppleLanguages", "(zh-Hans)"]
        app.launch()
        let tab = app.tabBars.buttons["健康"]
        XCTAssertTrue(tab.waitForExistence(timeout: 16))
        app.openHealthTools()
        XCTAssertTrue(app.buttons["sportMonth"].waitForExistence(timeout: 6))
        return app
    }

    @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = "Lymma-sport-" + name
        picture.lifetime = .keepAlways
        add(picture)
    }

    @MainActor func testDashboardAndCalendar() {
        let app = launch()
        XCTAssertFalse(app.buttons["openLibrary"].exists)
        XCTAssertTrue(app.buttons["startSportToday"].isHittable)
        XCTAssertTrue(app.buttons["sportWeek.0"].exists)
        capture(app, "overview")
        let bars = app.descendants(matching: .any)["sportBars"].firstMatch
        if bars.isHittable {
            bars.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            XCTAssertTrue(app.buttons["clearSportPoint"].waitForExistence(timeout: 4))
            app.buttons["clearSportPoint"].tap()
        }
        app.buttons["sportMonth"].tap()
        let month = app.buttons["chooseMonth"]
        XCTAssertTrue(month.waitForExistence(timeout: 6))
        XCTAssertFalse(app.tabBars.buttons["健康"].isHittable)
        let original = month.label
        capture(app, "calendar")
        app.buttons["nextMonth"].tap()
        XCTAssertNotEqual(month.label, original)
        app.buttons["previousMonth"].tap()
        XCTAssertEqual(month.label, original)
        month.tap()
        XCTAssertTrue(app.buttons["month.2"].waitForExistence(timeout: 4))
        capture(app, "months")
        app.buttons["month.2"].tap()
        XCTAssertTrue(month.label.hasSuffix("年2月"))
        app.buttons["calendarDay.2"].tap()
        XCTAssertTrue(app.buttons["calendarDay.2"].isSelected)
        app.buttons["calendarToday"].tap()
        XCTAssertEqual(month.label, original)
    }

    @MainActor func testEditAndPropose() {
        let app = launch()
        app.buttons["sportMonth"].tap()
        let edit = app.buttons["editCalendarDay"]
        XCTAssertTrue(edit.waitForExistence(timeout: 6))
        edit.tap()
        let title = app.textFields["dayTitle"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["scheduleAdd"].exists)
        capture(app, "editor")
        app.buttons["休息"].tap()
        app.buttons["cancelDay"].tap()
        XCTAssertTrue(edit.waitForExistence(timeout: 4))
        edit.tap()
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        app.buttons["休息"].tap()
        app.buttons["saveDay"].tap()
        XCTAssertTrue(app.buttons["calendarDayTitle"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["calendarDayTitle"].label.contains("休息"))
        app.buttons["proposeWeek"].tap()
        XCTAssertTrue(app.buttons["cancelProposal"].waitForExistence(timeout: 4))
        capture(app, "proposal")
        app.buttons["cancelProposal"].tap()
        XCTAssertTrue(edit.waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["calendarDayTitle"].label.contains("休息"))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["editSportToday"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["editSportToday"].label.contains("休息"))
        app.tabBars.buttons["运动"].tap()
        XCTAssertEqual(app.buttons["startWorkout"].value as? String, "休息日")
        XCTAssertEqual(app.buttons["startWorkout"].label, "开练")
    }

    @MainActor func testTextPlanAndAdoptOnlySelectedDays() {
        let app = launch()
        app.buttons["sportMonth"].tap()
        let edit = app.buttons["editCalendarDay"]
        XCTAssertTrue(edit.waitForExistence(timeout: 6))
        edit.tap()
        let title = app.textFields["dayTitle"]
        XCTAssertTrue(title.waitForExistence(timeout: 6))
        title.tap()
        title.typeText("A")
        app.buttons["saveDay"].tap()
        let name = app.buttons["calendarDayTitle"]
        XCTAssertTrue(name.waitForExistence(timeout: 6))
        XCTAssertTrue(name.label.contains("A"))
        app.buttons["proposeWeek"].tap()
        let apply = app.buttons["applyProposal"]
        XCTAssertTrue(apply.waitForExistence(timeout: 6))
        let calendar = Calendar(identifier: .gregorian)
        let date = calendar.dateComponents([.year, .month, .day], from: Date.now)
        let identifier = String(format: "proposal.%04d-%02d-%02d", date.year!, date.month!, date.day!)
        let today = app.buttons[identifier]
        if !today.isHittable { app.swipeUp() }
        XCTAssertFalse(today.isSelected)
        let proposals = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'proposal.'"))
        let other = proposals.element(boundBy: 0).identifier == identifier ? proposals.element(boundBy: 1)
                                                                         : proposals.element(boundBy: 0)
        if !other.isSelected { other.tap() }
        XCTAssertTrue(apply.isEnabled)
        apply.tap()
        XCTAssertTrue(edit.waitForExistence(timeout: 6))
        XCTAssertTrue(name.label.contains("A"))
    }

    @MainActor func testTrends() {
        let app = launch()
        app.buttons["trendRange.30"].tap()
        XCTAssertTrue(app.buttons["trendRange.30"].isSelected)
        app.buttons["weightTrend"].tap()
        XCTAssertTrue(app.buttons["closeTrend"].waitForExistence(timeout: 5))
        capture(app, "body")
        app.buttons["closeTrend"].tap()
        XCTAssertTrue(app.buttons["fatTrend"].waitForExistence(timeout: 5))
        app.swipeUp()
        let menu = app.buttons["sportMetric"]
        XCTAssertTrue(menu.isHittable)
        menu.tap()
        XCTAssertTrue(app.buttons["负重训练量"].waitForExistence(timeout: 4))
        app.buttons["负重训练量"].tap()
        XCTAssertTrue(menu.label.contains("负重训练量"))
        capture(app, "trends")
        menu.tap()
        app.buttons["训练天数"].tap()
        XCTAssertTrue(app.staticTexts["暂无记录"].waitForExistence(timeout: 5))
    }
}
