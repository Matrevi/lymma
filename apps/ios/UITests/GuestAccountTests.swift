import XCTest

@MainActor final class GuestAccountTests: XCTestCase {
    private func launch(brand: Bool = false, signedIn: Bool = true) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-test-journal", UUID().uuidString, "-AppleLanguages", "(zh-Hans)",
                               "-mochi-room-hour", "10"]
        if signedIn { app.launchArguments.append("-test-signed-in") }
        if brand { app.launchArguments.append("-test-brand-launch") }
        app.launch()
        return app
    }

    private func capture(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Lymma-" + name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testNewAccountLayoutAndEmptyLibrary() {
        let app = launch()
        XCTAssertTrue(app.buttons["startWorkout"].waitForExistence(timeout: 12))
        XCTAssertFalse(app.buttons["homeLogin"].exists)
        let room = app.descendants(matching: .any)["homeMochi"].firstMatch
        let week = app.descendants(matching: .any)["weeklyProgress"]
        let start = app.buttons["startWorkout"]
        XCTAssertTrue(room.waitForExistence(timeout: 5))
        XCTAssertTrue(week.waitForExistence(timeout: 5))
        XCTAssertEqual(week.label, "本周已训练0天")
        XCTAssertTrue(start.isHittable)
        XCTAssertEqual(start.label, "选动作")
        let energy = app.descendants(matching: .any)["energyReading"]
        let water = app.descendants(matching: .any)["homeWater"]
        let weather = app.descendants(matching: .any)["todayWeather"]
        XCTAssertEqual(energy.label, "今日消耗暂无读数")
        XCTAssertEqual(water.label, "已喝0毫升")
        XCTAssertEqual(weather.label, "暂无天气")
        XCTAssertEqual(app.staticTexts["planDirection"].label, "未安排")
        XCTAssertLessThanOrEqual(energy.frame.maxY, start.frame.minY)
        XCTAssertLessThanOrEqual(start.frame.maxY, week.frame.minY)
        XCTAssertLessThanOrEqual(week.frame.maxY, water.frame.minY)
        capture(app, "empty-home")
        start.tap()
        XCTAssertTrue(app.navigationBars["动作库"].waitForExistence(timeout: 5))
        app.openProfile()
        let profile = app.buttons["profileAccount"]
        XCTAssertTrue(profile.waitForExistence(timeout: 5))
        XCTAssertEqual(profile.label, "我的账号")
        XCTAssertTrue(app.buttons["profileNickname"].exists)
        XCTAssertTrue(app.buttons["profileIdentity"].exists)
        XCTAssertTrue(app.buttons["trainingYearPicker"].exists)
        XCTAssertEqual(app.staticTexts["trainingYearTotal"].label, "已自律 0 天")
        XCTAssertTrue(app.buttons["trainingYearChart"].isHittable)
        XCTAssertTrue((app.buttons["profileBadges"].value as? String)?.contains("已获得 0 枚") == true)
        capture(app, "empty-profile")
    }

    func testSameHomeProportionsWithAndWithoutData() {
        let app = launch()
        func positions() -> [String: CGFloat] {
            let all = app.descendants(matching: .any)
            let room = all["homeMochi"].firstMatch
            XCTAssertTrue(room.waitForExistence(timeout: 12))
            XCTAssertTrue(app.buttons["startWorkout"].isHittable)
            let energy = all["energyReading"].frame
            let weather = all["todayWeather"].frame
            let action = app.buttons["startWorkout"].frame
            return ["小屋顶部": room.frame.minY, "小屋底部": room.frame.maxY,
                    "消耗": energy.midY, "天气": weather.midY, "训练操作": action.midY,
                    "本周": all["weeklyProgress"].frame.midY, "饮水": all["homeWater"].frame.midY,
                    "刻度右沿": energy.maxX, "天气左沿": weather.minX, "训练操作左沿": action.minX,
                    "标签栏": app.tabBars.firstMatch.frame.minY]
        }
        let blank = positions()
        capture(app, "empty-four-rows")
        app.terminate()
        app.launchArguments.append("-preview-content")
        app.launch()
        let filled = positions()
        XCTAssertTrue(app.descendants(matching: .any)["energyReading"].label.contains("335"))
        capture(app, "full-dashboard")
        for (name, value) in blank {
            guard let other = filled[name] else { return XCTFail(name) }
            XCTAssertEqual(value, other, accuracy: 1, name)
        }
    }

    func testDashboardPositionsWithAndWithoutData() {
        let app = launch()
        func positions(_ prefix: String) -> [String: CGRect] {
            let all = app.descendants(matching: .any)
            var result = [String: CGRect]()
            func record(_ identifiers: [String]) {
                guard let first = identifiers.first, all[first].firstMatch.waitForExistence(timeout: 5) else {
                    return XCTFail("未显示预期页面")
                }
                for id in identifiers {
                    let element = all[id].firstMatch
                    guard element.exists else { return XCTFail(id) }
                    result[id] = element.frame
                }
            }
            XCTAssertTrue(app.buttons["startWorkout"].waitForExistence(timeout: 12))
            app.openHealthTools()
            record(["sportMonth", "editSportToday", "openLibrary", "trendRange.7",
                    "weightTrend", "fatTrend", "sportMetric", "sportBars"])
            capture(app, prefix + "-sport")
            app.openHealthTools(food: true)
            record(["mealPlanner", "intakeGoal", "recordMeal", "waterPlan", "mealRecommendation", "catalog"])
            capture(app, prefix + "-nutrition")
            app.openProfile()
            record(["profileBadges", "trainingYearPicker", "trainingYearChart", "profileSpace"])
            capture(app, prefix + "-me")
            return result
        }
        let empty = positions("empty")
        app.terminate()
        app.launchArguments.append("-preview-content")
        app.launch()
        let filled = positions("full-dashboard")
        for (id, frame) in empty {
            guard let other = filled[id] else { return XCTFail(id) }
            XCTAssertEqual(frame.minY, other.minY, accuracy: 1, id)
            XCTAssertEqual(frame.height, other.height, accuracy: 1, id)
        }
    }

    func testPersonalContentAppearsOnlyAfterAnAction() {
        let app = launch()
        XCTAssertTrue(app.buttons["startWorkout"].waitForExistence(timeout: 10))
        app.openHealthTools()
        XCTAssertTrue(app.buttons["openLibrary"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["weightTrend"].value as? String, "暂无记录")
        XCTAssertEqual(app.buttons["fatTrend"].value as? String, "暂无记录")
        XCTAssertTrue(app.buttons["trendRange.7"].isSelected)
        XCTAssertTrue(app.descendants(matching: .any)["sportBars"].exists)
        XCTAssertFalse(app.buttons["startSportToday"].exists)
        capture(app, "empty-sport")
        app.buttons["weightTrend"].tap()
        XCTAssertTrue(app.buttons["closeTrend"].waitForExistence(timeout: 5))
        app.buttons["closeTrend"].tap()
        app.tabBars.buttons["社交"].tap()
        app.buttons["关注"].tap()
        XCTAssertTrue(app.buttons["去看推荐"].waitForExistence(timeout: 5))
        app.openHealthTools(food: true)
        let water = app.buttons["water250"]
        XCTAssertTrue(water.waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["intakeGoal"].label, "今日摄入 0 大卡")
        XCTAssertTrue(app.buttons["mealRecommendation"].label.contains("暂无推荐"))
        XCTAssertEqual(app.buttons["waterPlan"].value as? String, "0 mL")
        capture(app, "empty-nutrition")
        water.tap()
        app.tabBars.buttons["运动"].tap()
        let amount = app.descendants(matching: .any)["homeWater"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        XCTAssertEqual(amount.label, "已喝250毫升")
        XCTAssertTrue(app.buttons["startWorkout"].isHittable)
        app.openProfile()
        app.buttons["profileSpace"].tap()
        XCTAssertTrue(app.buttons["spaceSignature"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["spaceCover"].exists)
        XCTAssertTrue(app.buttons["spaceAvatar"].exists)
        XCTAssertTrue(app.buttons["spaceBadgeDisplay"].exists)
        capture(app, "empty-space")
    }

    func testColdStartAndWarmResume() {
        let app = launch(brand: true)
        let clip = app.buttons["brandLaunch"]
        XCTAssertTrue(clip.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["startWorkout"].waitForExistence(timeout: 12))
        XCTAssertTrue(clip.waitForNonExistence(timeout: 2))
        XCTAssertTrue(app.buttons["startWorkout"].isHittable)
        app.openProfile()
        let profile = app.buttons["profileAccount"]
        XCTAssertTrue(profile.waitForExistence(timeout: 5))
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertFalse(clip.exists)
        XCTAssertTrue(profile.wait(for: \.isHittable, toEqual: true, timeout: 6))
        app.closeProfile()
        XCTAssertTrue(app.tabBars.buttons["社交"].isSelected)
        app.tabBars.buttons["运动"].tap()
        XCTAssertFalse(app.buttons["homeLogin"].exists)
    }

    func testSkipIntro() {
        let app = launch(brand: true)
        let skip = app.buttons["brandLaunch"]
        XCTAssertTrue(skip.waitForExistence(timeout: 5))
        skip.tap()
        XCTAssertTrue(app.buttons["startWorkout"].waitForExistence(timeout: 3))
        XCTAssertFalse(skip.exists)
    }

    func testBackgroundInterruptsIntro() {
        let app = launch(brand: true)
        let intro = app.buttons["brandLaunch"]
        XCTAssertTrue(intro.waitForExistence(timeout: 5))
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertFalse(intro.exists)
        XCTAssertTrue(app.buttons["startWorkout"].waitForExistence(timeout: 4))
    }

    private func assertLogin(_ app: XCUIApplication) {
        XCTAssertTrue(app.textFields["loginEmail"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.secureTextFields["loginPassword"].exists)
        XCTAssertTrue(app.buttons["submitAccount"].exists)
        XCTAssertFalse(app.buttons["closeAccount"].exists)
        XCTAssertFalse(app.tabBars.firstMatch.exists)
        XCTAssertFalse(app.buttons["brandLaunch"].exists)
        XCTAssertFalse(app.buttons["startWorkout"].exists)
        XCTAssertFalse(app.buttons["homeLogin"].exists)
        XCTAssertFalse(app.staticTexts["homeGuestStatus"].exists)
    }

    private func enter(_ field: XCUIElement, _ value: String) {
        field.tap()
        field.typeText(value)
    }

    // 保留产品的密码自动填充，测试不保存合成账号的密码。
    private func declinePasswordSave(_ app: XCUIApplication) {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let later = NSPredicate(format: "label IN %@", ["Not Now", "暂不", "以后再说", "现在不"])
        // 首次写入钥匙串时，底栏可能先于系统提示变得可点。
        let systemButton = springboard.buttons.matching(later).firstMatch
        let appButton = app.buttons.matching(later).firstMatch
        // 真机也会显示「以后」，只在保存密码的弹窗内点击这个通用按钮。
        let passwordSheetButtons = [app, springboard].map { $0.sheets["保存密码？"].buttons["以后"] }
        let dismissButtons = [systemButton, appButton] + passwordSheetButtons
        let deadline = ContinuousClock.now.advanced(by: .seconds(45))
        while ContinuousClock.now < deadline {
            if let dismiss = dismissButtons.first(where: { $0.exists && $0.isHittable }) {
                dismiss.tap()
                XCTAssertTrue(dismiss.waitForNonExistence(timeout: 5))
                break
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        }
        XCTAssertTrue(app.tabBars.buttons["社交"].wait(for: \.isHittable, toEqual: true, timeout: 5))
    }

    private func enterNewPassword(_ app: XCUIApplication, value: String) {
        let password = app.secureTextFields["loginPassword"]
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let fill = NSPredicate(format: "label IN %@", ["Fill Strong Password", "填充强密码", "使用强密码"])
        let close = NSPredicate(format: "label IN %@", ["Close", "关闭"])
        if springboard.buttons.matching(fill).firstMatch.waitForExistence(timeout: 2),
           springboard.buttons.matching(close).firstMatch.exists {
            springboard.buttons.matching(close).firstMatch.tap()
        } else if app.buttons.matching(fill).firstMatch.exists, app.buttons.matching(close).firstMatch.exists {
            app.buttons.matching(close).firstMatch.tap()
        }
        // 点回输入框，收起系统的强密码建议，按用户自行输入的路径注册。
        password.tap()
        password.typeText(value)
        enter(app.secureTextFields["repeatPassword"], value + "\n")
    }

    func testLoginIsRequiredAndRejectsWrongCredentials() {
        let app = launch(brand: true, signedIn: false)
        assertLogin(app)
        capture(app, "login")
        app.swipeLeft()
        app.swipeDown()
        assertLogin(app)
        let change = app.buttons["switchAccountMode"]
        change.tap()
        let confirmation = app.secureTextFields["repeatPassword"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 4))
        capture(app, "registration")
        change.tap()
        XCTAssertTrue(confirmation.waitForNonExistence(timeout: 4))
        enter(app.textFields["loginEmail"], "Jason")
        enter(app.secureTextFields["loginPassword"], "123450\n")
        XCTAssertTrue(app.staticTexts["账号或密码不正确"].waitForExistence(timeout: 5))
        assertLogin(app)
    }

    func testDemoSessionRestoresAndSignsOut() {
        let app = launch(signedIn: false)
        assertLogin(app)
        enter(app.textFields["loginEmail"], "Jason")
        enter(app.secureTextFields["loginPassword"], "123456\n")
        XCTAssertTrue(app.buttons["startWorkout"].waitForExistence(timeout: 8))
        declinePasswordSave(app)
        XCTAssertFalse(app.buttons["homeLogin"].exists)
        let energy = app.descendants(matching: .any)["energyReading"]
        XCTAssertTrue(energy.label.contains("335"))
        capture(app, "demo-home")
        app.openHealthTools()
        XCTAssertNotEqual(app.buttons["weightTrend"].value as? String, "暂无记录")
        app.openHealthTools(food: true)
        XCTAssertTrue(app.buttons["intakeGoal"].label.contains("926"))
        XCTAssertEqual(app.buttons["waterPlan"].value as? String, "1250 mL")
        app.buttons["water250"].tap()
        XCTAssertEqual(app.buttons["waterPlan"].value as? String, "1500 mL")
        app.openProfile()
        let account = app.buttons["profileAccount"]
        XCTAssertEqual(app.buttons["profileNickname"].label, "Jason")
        XCTAssertNotEqual(app.staticTexts["trainingYearTotal"].label, "已自律 0 天")
        capture(app, "demo-profile")
        app.buttons["profileHistory"].tap()
        XCTAssertTrue(app.staticTexts["historySet"].firstMatch.waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        app.terminate()
        app.launch()
        XCTAssertTrue(energy.waitForExistence(timeout: 10))
        XCTAssertTrue(energy.label.contains("335"))
        XCTAssertFalse(app.textFields["loginEmail"].exists)
        app.openHealthTools(food: true)
        XCTAssertEqual(app.buttons["waterPlan"].value as? String, "1250 mL")
        app.openProfile()
        account.tap()
        XCTAssertTrue(app.buttons["signOut"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["accountEmail"].label, "Jason")
        app.buttons["signOut"].tap()
        app.buttons["confirmSignOut"].firstMatch.tap()
        assertLogin(app)
        app.terminate()
        app.launch()
        assertLogin(app)
    }

    func testRegisterSignOutAndSignIn() {
        let app = launch(signedIn: false)
        assertLogin(app)
        app.buttons["switchAccountMode"].tap()
        let email = app.textFields["loginEmail"]
        let password = app.secureTextFields["loginPassword"]
        // 从邮箱按「下一项」，避免第一次点密码框被「隐藏邮件地址」浮层拦截。
        enter(email, "runner@example.org\n")
        enterNewPassword(app, value: "Running09")
        let start = app.buttons["startWorkout"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        declinePasswordSave(app)
        app.terminate()
        app.launch()
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        app.openProfile()
        let account = app.buttons["profileAccount"]
        XCTAssertEqual(account.label, "我的账号")
        account.tap()
        let signOut = app.buttons["signOut"]
        XCTAssertTrue(signOut.waitForExistence(timeout: 5))
        signOut.tap()
        let confirm = app.buttons["confirmSignOut"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 4))
        let cancel = app.buttons["取消"].firstMatch
        if cancel.exists {
            cancel.tap()
        } else {
            // 新版系统通过轻点弹出菜单外部取消。
            app.otherElements["PopoverDismissRegion"].firstMatch
                .coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.8)).tap()
        }
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 4))
        XCTAssertTrue(signOut.wait(for: \.isHittable, toEqual: true, timeout: 4))
        app.buttons["closeAccount"].tap()
        XCTAssertTrue(account.waitForExistence(timeout: 4))
        account.tap()
        signOut.tap()
        app.buttons["confirmSignOut"].firstMatch.tap()
        assertLogin(app)
        app.terminate()
        app.launch()
        assertLogin(app)
        enter(email, "runner@example.org")
        enter(password, "Running09\n")
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        declinePasswordSave(app)
        XCTAssertFalse(account.exists)
    }

    func testBackgroundClearsSecretsAndRetainsEmail() {
        let app = launch(signedIn: false)
        assertLogin(app)
        let email = app.textFields["loginEmail"]
        let field = app.secureTextFields["loginPassword"]
        XCTAssertTrue(email.waitForExistence(timeout: 5))
        email.tap()
        email.typeText("walker@example.org")
        field.tap()
        field.typeText("Example21")
        app.buttons["显示密码"].tap()
        XCTAssertTrue(app.textFields["loginPassword"].exists)
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(email.value as? String, "walker@example.org")
        XCTAssertEqual(field.value as? String, field.placeholderValue)
    }
}
