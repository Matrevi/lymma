import XCTest

@MainActor final class SettingsUITests: XCTestCase {
    private func openSettings() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-test-journal", UUID().uuidString, "-preview-content", "-AppleLanguages", "(zh-Hans)"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["我的"].waitForExistence(timeout: 10))
        app.tabBars.buttons["我的"].tap()
        app.buttons["profileSettings"].tap()
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 5))
        return app
    }

    private func checkPage(_ app: XCUIApplication, _ title: String, _ name: String) {
        let bar = app.navigationBars[title]
        XCTAssertTrue(bar.waitForExistence(timeout: 4))
        XCTAssertEqual(bar.staticTexts[title].frame.midY, bar.buttons.firstMatch.frame.midY, accuracy: 4)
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
        checkPage(app, "设置", "settings")
        let appearance = app.buttons["settings.appearance"]
        guard appearance.waitForExistence(timeout: 4) else {
            XCTFail("未找到界面与显示")
            return
        }
        appearance.tap()
        checkPage(app, "界面与显示", "appearance")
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
        XCTAssertFalse(app.descendants(matching: .any)["homeMochi"].exists)
        let invitation = app.buttons["homeLogin"]
        XCTAssertTrue(invitation.waitForExistence(timeout: 4))
        XCTAssertGreaterThanOrEqual(invitation.frame.minY, app.descendants(matching: .any)["homeWater"].frame.maxY)
        XCTAssertLessThanOrEqual(invitation.frame.maxY, app.tabBars.firstMatch.frame.minY + 1)
        XCTAssertFalse(app.buttons["changeCharacter"].exists)
        let energy = app.descendants(matching: .any)["energyReading"]
        XCTAssertLessThan(energy.frame.minY - app.images["homeBrand"].frame.maxY, 100)
        XCTAssertGreaterThan(energy.frame.width, app.frame.width / 2)
        XCTAssertTrue(app.buttons["startWorkout"].isHittable)
    }

    func testSettingsGroupsAndReset() {
        let app = openSettings()
        app.buttons["settings.training"].tap()
        checkPage(app, "训练与计次", "settings-training")
        app.buttons["训练目标"].tap()
        XCTAssertTrue(app.textFields["calorieGoal"].waitForExistence(timeout: 4))
        back(app)
        back(app)
        app.buttons["settings.meals"].tap()
        checkPage(app, "饮食偏好", "settings-meals")
        app.steppers.buttons["Increment"].tap()
        app.buttons["饮食记录"].tap()
        app.buttons["mealPlanner"].tap()
        XCTAssertTrue(app.staticTexts["2 人份"].waitForExistence(timeout: 4))
        app.buttons["closeFood"].tap()
        back(app)
        back(app)
        app.buttons["settings.community"].tap()
        checkPage(app, "社群", "settings-community")
        XCTAssertTrue(app.buttons["推荐"].exists)
        app.buttons["关注"].tap()
        app.buttons["圈子"].tap()
        app.buttons["单列"].tap()
        back(app)
        app.buttons["settings.general"].tap()
        checkPage(app, "通用", "settings-general")
        let reset = app.buttons["恢复默认偏好"]
        reset.tap()
        app.alerts.buttons["取消"].tap()
        back(app)
        XCTAssertEqual(app.buttons["settings.community"].value as? String, "圈子")
        app.buttons["settings.general"].tap()
        reset.tap()
        app.alerts.buttons["恢复"].tap()
        back(app)
        XCTAssertEqual(app.buttons["settings.community"].value as? String, "推荐")
        for (id, name) in [("privacy", "数据与隐私"), ("about", "关于 Lymma")] {
            let link = app.buttons["settings." + id]
            reveal(link, in: app)
            link.tap()
            checkPage(app, name, "settings-" + id)
            back(app)
        }
    }
}
