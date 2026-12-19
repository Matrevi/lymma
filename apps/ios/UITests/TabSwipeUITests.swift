import XCTest

@MainActor final class TabSwipeUITests: XCTestCase {
    private func launch(preview: Bool = false) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-test-journal", UUID().uuidString, "-test-signed-in", "-AppleLanguages", "(zh-Hans)",
                               "-mochi-room-hour", "10"]
        if preview { app.launchArguments.append("-preview-content") }
        app.launch()
        selected("运动", in: app)
        return app
    }

    private func selected(_ label: String, in app: XCUIApplication) {
        let tab = app.tabBars.buttons[label]
        XCTAssertTrue(tab.exists || tab.waitForExistence(timeout: 10))
        XCTAssertTrue(tab.isSelected || tab.wait(for: \.isSelected, toEqual: true, timeout: 3), label)
    }

    private func drag(_ element: XCUIElement, from x: CGFloat, to end: CGFloat, y: CGFloat = 0.5) {
        let start = element.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
        let finish = element.coordinate(withNormalizedOffset: CGVector(dx: end, dy: y))
        start.press(forDuration: 0.06, thenDragTo: finish, withVelocity: .default, thenHoldForDuration: 0.15)
    }

    func testSwipeBetweenRootsAndKeepDateAndScope() {
        let app = launch()
        let room = app.descendants(matching: .any)["homeMochi"].firstMatch
        XCTAssertTrue(room.waitForExistence(timeout: 6))
        drag(room, from: 0.85, to: 0.24, y: 0.4)
        selected("健康", in: app)
        let first = app.buttons["healthDay.0"]
        let other = first.isSelected ? app.buttons["healthDay.1"] : first
        other.tap()
        XCTAssertTrue(other.isSelected)
        drag(app, from: 0.78, to: 0.19, y: 0.42)
        selected("社交", in: app)
        // 辅助字号使用系统菜单，常规字号直接点分段。
        if !app.buttons["圈子"].exists {
            app.buttons.containing(NSPredicate(format: "label BEGINSWITH %@", "内容范围")).firstMatch.tap()
        }
        app.buttons["圈子"].tap()
        XCTAssertTrue(app.buttons["joinedOnly"].exists)
        drag(app, from: 0.2, to: 0.79)
        selected("健康", in: app)
        XCTAssertTrue(other.isSelected)
        drag(app, from: 0.21, to: 0.79, y: 0.42)
        selected("运动", in: app)
        app.tabBars.buttons["社交"].tap()
        XCTAssertTrue(app.buttons["joinedOnly"].waitForExistence(timeout: 4))
    }

    func testKeepLocalGesturesAndNavigation() {
        let app = launch(preview: true)
        app.tabBars.buttons["健康"].tap()
        let date = app.buttons["healthDay.3"]
        XCTAssertTrue(date.waitForExistence(timeout: 5))
        let dayY = date.frame.midY / app.frame.height
        drag(app, from: 0.76, to: 0.18, y: dayY)
        selected("健康", in: app)
        drag(app, from: 0.55, to: 0.47, y: 0.42)
        selected("健康", in: app)
        drag(app, from: 0.98, to: 0.24, y: 0.42)
        selected("健康", in: app)
        app.buttons["healthTraining"].tap()
        XCTAssertTrue(app.buttons["sportMonth"].waitForExistence(timeout: 5))
        drag(app, from: 0.79, to: 0.2)
        XCTAssertTrue(app.buttons["sportMonth"].exists)
        app.tabBars.buttons["运动"].tap()
        let room = app.descendants(matching: .any)["homeMochi"].firstMatch
        XCTAssertTrue(room.waitForExistence(timeout: 5))
        drag(room, from: 0.83, to: 0.2, y: 0.35)
        selected("健康", in: app)
        XCTAssertTrue(app.buttons["sportMonth"].exists)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["healthMonth"].waitForExistence(timeout: 5))
        app.buttons["healthLog"].tap()
        app.buttons["healthAddMeal"].tap()
        let field = app.descendants(matching: .any)["mealName"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        drag(field, from: 0.75, to: 0.22)
        XCTAssertTrue(field.exists)
        app.buttons["closeFood"].tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 4))
        selected("健康", in: app)
    }

    func testScrolledFeedAndEndStops() {
        let app = launch(preview: true)
        drag(app, from: 0.21, to: 0.75, y: 0.73)
        selected("运动", in: app)
        app.tabBars.buttons["社交"].tap()
        let story = app.buttons["post.tennis"]
        XCTAssertTrue(story.waitForExistence(timeout: 5))
        app.swipeUp()
        XCTAssertTrue(story.isHittable)
        let before = story.frame.minY
        drag(app, from: 0.8, to: 0.22)
        selected("社交", in: app)
        drag(app, from: 0.23, to: 0.81)
        selected("健康", in: app)
        drag(app, from: 0.8, to: 0.2, y: 0.42)
        selected("社交", in: app)
        XCTAssertTrue(story.isHittable)
        XCTAssertEqual(story.frame.minY, before, accuracy: 3)
    }

    func testReservedAreasAndQuickSwipeFromMetrics() {
        let app = launch(preview: true)
        let room = app.descendants(matching: .any)["homeMochi"].firstMatch
        XCTAssertTrue(room.waitForExistence(timeout: 6))
        drag(room, from: 0.5, to: 0.12, y: 0.55)
        selected("运动", in: app)
        let metrics = app.descendants(matching: .any)["energyReading"].firstMatch
        let y = metrics.frame.midY / app.frame.height
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.78, dy: y))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.32, dy: y))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0)
        selected("健康", in: app)
        let chart = app.buttons["healthTrends"]
        if !chart.isHittable { app.swipeUp() }
        drag(chart, from: 0.8, to: 0.2, y: 0.62)
        selected("健康", in: app)
        XCTAssertFalse(app.buttons["healthRow.6"].exists)
        app.tabBars.buttons["社交"].tap()
        let pickerY = app.buttons["关注"].frame.midY / app.frame.height
        drag(app, from: 0.16, to: 0.57, y: pickerY)
        selected("社交", in: app)
    }
}
