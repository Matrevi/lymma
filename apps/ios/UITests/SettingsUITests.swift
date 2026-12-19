import XCTest

@MainActor final class SettingsUITests: XCTestCase {
    private func openSettings() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-test-journal", UUID().uuidString, "-AppleLanguages", "(zh-Hans)"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["我的"].waitForExistence(timeout: 10))
        app.tabBars.buttons["我的"].tap()
        app.buttons["profileSettings"].tap()
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 5))
        return app
    }

    private func capture(_ app: XCUIApplication, _ name: String) {
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = "Lymma-" + name
        image.lifetime = .keepAlways
        add(image)
    }

    private func back(_ app: XCUIApplication) {
        app.navigationBars.buttons.firstMatch.tap()
    }

    private func reveal(_ item: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<4 {
            if item.exists && item.isHittable { return }
            app.swipeUp()
        }
        XCTAssertTrue(item.isHittable)
    }

    func testAppearanceAndHome() {
        let app = openSettings()
        XCTAssertTrue(app.navigationBars.buttons.firstMatch.waitForExistence(timeout: 3))
        XCTAssertTrue(app.tabBars.firstMatch.waitForNonExistence(timeout: 4))
        capture(app, "settings")
        let appearance = app.buttons["settings.appearance"]
        guard appearance.waitForExistence(timeout: 4) else {
            XCTFail("未找到界面与显示")
            return
        }
        appearance.tap()
        XCTAssertTrue(app.navigationBars["界面与显示"].waitForExistence(timeout: 5))
        capture(app, "appearance")
        for name in ["dark", "light", "system"] {
            let choice = app.buttons["appearance." + name]
            reveal(choice, in: app)
            choice.tap()
            XCTAssertTrue(choice.wait(for: \.isSelected, toEqual: true, timeout: 4))
        }
        for key in ["weather", "character"] {
            let toggle = app.switches["settings." + key].firstMatch
            reveal(toggle, in: app)
            let control = toggle.switches.firstMatch
            (control.exists ? control : toggle).tap()
            XCTAssertEqual(toggle.value as? String, "0")
        }
        back(app)
        back(app)
        XCTAssertTrue(app.tabBars.buttons["首页"].waitForExistence(timeout: 4))
        app.tabBars.buttons["首页"].tap()
        XCTAssertTrue(app.buttons["startWorkout"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.descendants(matching: .any)["todayWeather"].exists)
        XCTAssertGreaterThan(app.buttons["startWorkout"].frame.width, app.frame.width / 2)
    }

    func testSettingsGroupsAndReset() {
        let app = openSettings()
        app.buttons["settings.training"].tap()
        XCTAssertTrue(app.navigationBars["训练与计次"].waitForExistence(timeout: 5))
        app.buttons["训练目标"].tap()
        XCTAssertTrue(app.textFields["calorieGoal"].waitForExistence(timeout: 4))
        back(app)
        back(app)
        app.buttons["settings.meals"].tap()
        app.steppers.buttons["Increment"].tap()
        app.buttons["饮食记录"].tap()
        XCTAssertTrue(app.staticTexts["2 人份"].waitForExistence(timeout: 4))
        back(app)
        back(app)
        app.buttons["settings.community"].tap()
        app.buttons["好友"].tap()
        app.buttons["单列"].tap()
        back(app)
        app.buttons["settings.general"].tap()
        let reset = app.buttons["恢复默认偏好"]
        reset.tap()
        app.alerts.buttons["取消"].tap()
        back(app)
        XCTAssertEqual(app.buttons["settings.community"].value as? String, "好友")
        app.buttons["settings.general"].tap()
        reset.tap()
        app.alerts.buttons["恢复"].tap()
        back(app)
        XCTAssertEqual(app.buttons["settings.community"].value as? String, "社区")
        for name in ["数据与隐私", "关于 Lymma"] {
            let link = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
            reveal(link, in: app)
            link.tap()
            XCTAssertTrue(app.navigationBars[name].waitForExistence(timeout: 4))
            back(app)
        }
    }
}
