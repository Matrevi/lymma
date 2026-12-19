import XCTest

@MainActor final class GuestAccountTests: XCTestCase {
    private func launch(brand: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-test-journal", UUID().uuidString, "-AppleLanguages", "(zh-Hans)",
                               "-mochi-room-hour", "10"]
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

    func testGuestLayoutAndEmptyLibrary() {
        let app = launch()
        let login = app.buttons["homeLogin"]
        XCTAssertTrue(login.waitForExistence(timeout: 12))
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
        XCTAssertGreaterThanOrEqual(login.frame.height, 44)
        XCTAssertLessThanOrEqual(login.frame.maxY, start.frame.minY)
        let elements = [room, energy, weather, start, week, water, app.tabBars.firstMatch]
        let before = elements.map(\.frame)
        capture(app, "visitor-home")
        app.buttons["dismissLoginBanner"].tap()
        XCTAssertTrue(login.waitForNonExistence(timeout: 3))
        for (element, frame) in zip(elements, before) {
            XCTAssertEqual(element.frame.minY, frame.minY, accuracy: 1)
            XCTAssertEqual(element.frame.height, frame.height, accuracy: 1)
        }
        capture(app, "visitor-dismissed")
        start.tap()
        XCTAssertTrue(app.navigationBars["动作库"].waitForExistence(timeout: 5))
        app.tabBars.buttons["我的"].tap()
        let profile = app.buttons["profileAccount"]
        XCTAssertTrue(profile.waitForExistence(timeout: 5))
        XCTAssertEqual(profile.label, "未登录，登录 Lymma")
        XCTAssertFalse(app.buttons["profileNickname"].exists)
        XCTAssertFalse(app.buttons["profileIdentity"].exists)
        XCTAssertTrue(app.buttons["trainingYearPicker"].exists)
        XCTAssertEqual(app.staticTexts["trainingYearTotal"].label, "已自律 0 天")
        XCTAssertTrue(app.buttons["trainingYearChart"].isHittable)
        XCTAssertTrue((app.buttons["profileBadges"].value as? String)?.contains("已获得 0 枚") == true)
        capture(app, "visitor-profile")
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
        capture(app, "visitor-four-rows")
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
            XCTAssertTrue(app.buttons["homeLogin"].waitForExistence(timeout: 12))
            app.tabBars.buttons["运动"].tap()
            record(["sportMonth", "editSportToday", "openLibrary", "trendRange.7",
                    "weightTrend", "fatTrend", "sportMetric", "sportBars"])
            capture(app, prefix + "-sport")
            app.tabBars.buttons["饮食"].tap()
            record(["mealPlanner", "intakeGoal", "recordMeal", "waterPlan", "mealRecommendation", "catalog"])
            capture(app, prefix + "-nutrition")
            app.tabBars.buttons["我的"].tap()
            record(["profileBadges", "trainingYearPicker", "trainingYearChart", "profileSpace"])
            capture(app, prefix + "-me")
            return result
        }
        let empty = positions("visitor")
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
        XCTAssertTrue(app.buttons["homeLogin"].waitForExistence(timeout: 10))
        app.tabBars.buttons["运动"].tap()
        XCTAssertTrue(app.buttons["openLibrary"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["weightTrend"].value as? String, "暂无记录")
        XCTAssertEqual(app.buttons["fatTrend"].value as? String, "暂无记录")
        XCTAssertTrue(app.buttons["trendRange.7"].isSelected)
        XCTAssertTrue(app.descendants(matching: .any)["sportBars"].exists)
        XCTAssertFalse(app.buttons["startSportToday"].exists)
        capture(app, "visitor-sport")
        app.buttons["weightTrend"].tap()
        XCTAssertTrue(app.buttons["closeTrend"].waitForExistence(timeout: 5))
        app.buttons["closeTrend"].tap()
        app.tabBars.buttons["社群"].tap()
        app.buttons["关注"].tap()
        XCTAssertTrue(app.buttons["去看推荐"].waitForExistence(timeout: 5))
        app.tabBars.buttons["饮食"].tap()
        let water = app.buttons["water250"]
        XCTAssertTrue(water.waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["intakeGoal"].label, "今日摄入 0 大卡")
        XCTAssertTrue(app.buttons["mealRecommendation"].label.contains("暂无推荐"))
        XCTAssertEqual(app.buttons["waterPlan"].value as? String, "0 mL")
        capture(app, "visitor-nutrition")
        water.tap()
        app.tabBars.buttons["首页"].tap()
        let amount = app.descendants(matching: .any)["homeWater"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        XCTAssertEqual(amount.label, "已喝250毫升")
        XCTAssertTrue(app.buttons["startWorkout"].isHittable)
        XCTAssertLessThanOrEqual(app.buttons["homeLogin"].frame.maxY, app.buttons["startWorkout"].frame.minY)
        app.tabBars.buttons["我的"].tap()
        app.buttons["profileSpace"].tap()
        XCTAssertTrue(app.buttons["profileAccount"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["spaceCover"].exists)
        XCTAssertFalse(app.buttons["spaceAvatar"].exists)
        XCTAssertFalse(app.buttons["spaceSignature"].exists)
        capture(app, "visitor-space")
        app.buttons["profileAccount"].tap()
        XCTAssertTrue(app.textFields["loginEmail"].waitForExistence(timeout: 5))
        app.buttons["closeAccount"].tap()
        XCTAssertTrue(app.buttons["spaceBadgeDisplay"].waitForExistence(timeout: 5))
    }

    func testColdStartAndWarmResume() {
        let app = launch(brand: true)
        let clip = app.buttons["brandLaunch"]
        XCTAssertTrue(clip.waitForExistence(timeout: 5))
        let login = app.buttons["homeLogin"]
        XCTAssertTrue(login.waitForExistence(timeout: 12))
        // 淡出期间首页和片尾可能同时出现在辅助功能树中，等过渡真正结束。
        XCTAssertTrue(clip.waitForNonExistence(timeout: 2))
        XCTAssertTrue(login.isHittable)
        XCTAssertTrue(app.buttons["startWorkout"].isHittable)
        XCTAssertLessThanOrEqual(login.frame.maxY, app.tabBars.firstMatch.frame.minY + 1)
        app.buttons["dismissLoginBanner"].tap()
        XCTAssertTrue(login.waitForNonExistence(timeout: 2))
        app.tabBars.buttons["我的"].tap()
        let profile = app.buttons["profileAccount"]
        XCTAssertTrue(profile.waitForExistence(timeout: 5))
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertFalse(clip.exists)
        XCTAssertTrue(profile.wait(for: \.isHittable, toEqual: true, timeout: 6))
        XCTAssertTrue(app.tabBars.buttons["我的"].isSelected)
        app.tabBars.buttons["首页"].tap()
        XCTAssertFalse(login.exists)
    }

    func testSkipIntro() {
        let app = launch(brand: true)
        let skip = app.buttons["brandLaunch"]
        XCTAssertTrue(skip.waitForExistence(timeout: 5))
        skip.tap()
        XCTAssertTrue(app.buttons["homeLogin"].waitForExistence(timeout: 3))
        XCTAssertFalse(skip.exists)
    }

    func testBackgroundInterruptsIntro() {
        let app = launch(brand: true)
        let intro = app.buttons["brandLaunch"]
        XCTAssertTrue(intro.waitForExistence(timeout: 5))
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertFalse(intro.exists)
        XCTAssertTrue(app.buttons["homeLogin"].waitForExistence(timeout: 4))
    }

    func testGuestStatusDoesNotOpenAccount() {
        let app = launch()
        let status = app.staticTexts["homeGuestStatus"]
        let login = app.buttons["homeLogin"]
        let close = app.buttons["dismissLoginBanner"]
        let email = app.textFields["loginEmail"]
        XCTAssertTrue(login.waitForExistence(timeout: 12))
        guard status.waitForExistence(timeout: 3) else { return XCTFail("访客模式应为独立状态") }
        XCTAssertEqual(status.label, "访客模式")
        XCTAssertFalse(app.buttons["homeGuestStatus"].exists)
        XCTAssertEqual(login.label, "登录 Lymma")
        XCTAssertLessThanOrEqual(status.frame.maxX, login.frame.minX)
        XCTAssertLessThanOrEqual(login.frame.maxX, close.frame.minX)
        XCTAssertGreaterThanOrEqual(login.frame.height, 44)
        XCTAssertGreaterThanOrEqual(close.frame.height, 44)

        // 用实际屏幕坐标分别点击图标、文字和按钮左侧的间隙，避免辅助功能自动代点按钮。
        let room = app.descendants(matching: .any)["homeMochi"].firstMatch
        let activity = room.value as? String
        let origin = app.coordinate(withNormalizedOffset: .zero)
        for x in [status.frame.minX + 21, status.frame.midX, login.frame.minX - 8] {
            origin.withOffset(CGVector(dx: x, dy: status.frame.midY)).tap()
            guard !email.exists else { return XCTFail("点击状态区域 \(x) 意外打开登录") }
            XCTAssertTrue(login.isHittable && close.isHittable && app.buttons["startWorkout"].isHittable)
            XCTAssertEqual(room.value as? String, activity)
        }
        login.tap()
        XCTAssertTrue(email.waitForExistence(timeout: 5))
        app.buttons["closeAccount"].tap()
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        close.tap()
        XCTAssertTrue(login.waitForNonExistence(timeout: 3))
        XCTAssertFalse(status.exists)
        XCTAssertFalse(email.exists)
        XCTAssertTrue(app.buttons["startWorkout"].isHittable)
    }

    func testGuestEntrances() {
        let app = launch()
        let login = app.buttons["homeLogin"]
        XCTAssertTrue(login.waitForExistence(timeout: 12))
        XCTAssertGreaterThanOrEqual(app.buttons["dismissLoginBanner"].frame.width, 44)
        capture(app, "guest-home")
        login.tap()
        XCTAssertTrue(app.textFields["loginEmail"].waitForExistence(timeout: 5))
        capture(app, "guest-login")
        app.buttons["switchAccountMode"].tap()
        XCTAssertTrue(app.secureTextFields["repeatPassword"].waitForExistence(timeout: 4))
        capture(app, "guest-register")
        app.buttons["closeAccount"].tap()
        XCTAssertTrue(login.waitForExistence(timeout: 4))
        app.buttons["dismissLoginBanner"].tap()
        app.tabBars.buttons["我的"].tap()
        let entry = app.buttons["profileAccount"]
        XCTAssertTrue(entry.waitForExistence(timeout: 4))
        XCTAssertEqual(entry.label, "未登录，登录 Lymma")
        capture(app, "guest-profile")
        entry.tap()
        XCTAssertTrue(app.textFields["loginEmail"].waitForExistence(timeout: 4))
        app.buttons["closeAccount"].tap()
        XCTAssertTrue(entry.waitForExistence(timeout: 4))
        XCTAssertTrue(app.tabBars.buttons["我的"].isSelected)
    }

    func testDemoAccountRestoresGuestRecords() {
        let app = launch()
        let login = app.buttons["homeLogin"]
        guard login.waitForExistence(timeout: 12) else { return XCTFail("未显示登录键") }
        let tabs = app.tabBars.buttons
        tabs["饮食"].tap()
        app.buttons["water250"].tap()
        XCTAssertEqual(app.buttons["waterPlan"].value as? String, "250 mL")
        tabs["首页"].tap()
        login.tap()
        let user = app.textFields["loginEmail"]
        XCTAssertTrue(user.waitForExistence(timeout: 4))
        user.tap()
        user.typeText("Jason")
        let password = app.secureTextFields["loginPassword"]
        password.tap()
        password.typeText("123456\n")
        guard login.waitForNonExistence(timeout: 8), app.buttons["startWorkout"].waitForExistence(timeout: 6)
        else { return XCTFail("体验账号未进入首页") }
        let energy = app.descendants(matching: .any)["energyReading"]
        XCTAssertTrue(energy.label.contains("335"))
        capture(app, "demo-home")
        tabs["运动"].tap()
        XCTAssertNotEqual(app.buttons["weightTrend"].value as? String, "暂无记录")
        tabs["饮食"].tap()
        XCTAssertTrue(app.buttons["intakeGoal"].label.contains("926"))
        XCTAssertEqual(app.buttons["waterPlan"].value as? String, "1250 mL")
        app.buttons["water250"].tap()
        XCTAssertEqual(app.buttons["waterPlan"].value as? String, "1500 mL")
        tabs["我的"].tap()
        let account = app.buttons["profileAccount"]
        XCTAssertEqual(app.buttons["profileNickname"].label, "Jason")
        XCTAssertNotEqual(app.staticTexts["trainingYearTotal"].label, "已自律 0 天")
        capture(app, "demo-profile")
        app.buttons["profileHistory"].tap()
        XCTAssertTrue(app.staticTexts["historySet"].firstMatch.waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        account.tap()
        app.buttons["signOut"].tap()
        app.sheets.buttons["退出登录"].firstMatch.tap()
        XCTAssertTrue(account.waitForExistence(timeout: 5))
        XCTAssertEqual(account.label, "未登录，登录 Lymma")
        XCTAssertEqual(app.staticTexts["trainingYearTotal"].label, "已自律 0 天")
        tabs["饮食"].tap()
        XCTAssertEqual(app.buttons["waterPlan"].value as? String, "250 mL")
        XCTAssertEqual(app.buttons["intakeGoal"].label, "今日摄入 0 大卡")
        tabs["首页"].tap()
        XCTAssertTrue(login.waitForExistence(timeout: 5))
        XCTAssertFalse(energy.label.contains("335"))
    }

    func testRegisterSignOutAndSignIn() {
        let app = launch()
        let login = app.buttons["homeLogin"]
        XCTAssertTrue(login.waitForExistence(timeout: 12))
        login.tap()
        let change = app.buttons["switchAccountMode"]
        XCTAssertTrue(change.waitForExistence(timeout: 5))
        change.tap()
        func enter(_ field: XCUIElement, _ value: String) {
            field.tap()
            field.typeText(value)
        }
        let email = app.textFields["loginEmail"]
        let password = app.secureTextFields["loginPassword"]
        enter(email, "runner@example.org")
        enter(password, "Running09")
        enter(app.secureTextFields["repeatPassword"], "Running09\n")
        XCTAssertTrue(app.buttons["startWorkout"].waitForExistence(timeout: 8))
        XCTAssertFalse(login.exists)
        app.tabBars.buttons["我的"].tap()
        let account = app.buttons["profileAccount"]
        XCTAssertEqual(account.label, "我的账号")
        let grid = app.buttons["trainingYearChart"]
        let before = grid.frame
        account.tap()
        app.buttons["signOut"].tap()
        app.sheets.buttons["退出登录"].firstMatch.tap()
        XCTAssertTrue(account.waitForExistence(timeout: 4))
        XCTAssertEqual(account.label, "未登录，登录 Lymma")
        XCTAssertEqual(grid.frame.minY, before.minY, accuracy: 1)
        XCTAssertEqual(grid.frame.height, before.height, accuracy: 1)
        account.tap()
        enter(email, "runner@example.org")
        enter(password, "Running09\n")
        XCTAssertTrue(account.waitForExistence(timeout: 8))
        XCTAssertEqual(account.label, "我的账号")
    }

    func testBackgroundClearsSecretsAndRetainsEmail() {
        let app = launch()
        XCTAssertTrue(app.buttons["homeLogin"].waitForExistence(timeout: 10))
        app.buttons["homeLogin"].tap()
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
