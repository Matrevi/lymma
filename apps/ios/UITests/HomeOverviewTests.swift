import XCTest

final class HomeOverviewUITests: XCTestCase {
    @MainActor private func launch(hour: Int = 10) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-test-journal", UUID().uuidString, "-test-signed-in", "-preview-content", "-AppleLanguages", "(zh-Hans)",
                               "-mochi-room-hour", String(hour)]
        app.launch()
        XCTAssertTrue(app.buttons["mochi.preview"].waitForExistence(timeout: 12))
        return app
    }

    @MainActor private func replaceNumber(_ app: XCUIApplication, field: XCUIElement, with digits: String) {
        field.tap()
        app.buttons[field.identifier + ".clear"].tap()
        field.typeText(digits)
        XCTAssertEqual(field.value as? String, digits)
    }

    @MainActor func testMochiRotationAndReturn() {
        let app = launch()
        let figure = app.descendants(matching: .any)["homeMochi"].firstMatch
        XCTAssertTrue(figure.waitForExistence(timeout: 10))
        func waitForFront() -> Bool {
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "正面"), object: figure)
            return XCTWaiter.wait(for: [ready], timeout: 20) == .completed
        }
        XCTAssertTrue(waitForFront())
        XCTAssertLessThanOrEqual(figure.frame.maxY, app.buttons["mochi.preview"].frame.minY)
        func capture(_ label: String) {
            let image = XCTAttachment(screenshot: app.screenshot())
            image.name = "Lymma-" + label
            image.lifetime = .keepAlways
            add(image)
        }
        capture("home")
        func turn(_ fraction: CGFloat) {
            let origin = figure.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55))
            let end = figure.coordinate(withNormalizedOffset: CGVector(dx: 0.5 - fraction, dy: 0.55))
            origin.press(forDuration: 0.15, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        let background = figure.coordinate(withNormalizedOffset: CGVector(dx: 0.86, dy: 0.55))
        // 小屋背景的短拖应回弹，长距离横滑切页由 TabSwipeUITests 覆盖。
        let across = figure.coordinate(withNormalizedOffset: CGVector(dx: 0.71, dy: 0.55))
        background.press(forDuration: 0.1, thenDragTo: across, withVelocity: .slow, thenHoldForDuration: 0.2)
        XCTAssertTrue(app.tabBars.buttons["运动"].isSelected)
        XCTAssertEqual(figure.value as? String, "正面")
        capture("after-background-drag")
        turn(0.125)
        capture("mochi-45-left")
        turn(0.125)
        XCTAssertTrue((figure.value as? String)?.contains("侧面") == true)
        capture("mochi-side")
        XCTAssertFalse(app.buttons["changeCharacter"].exists)
        turn(0.25)
        XCTAssertEqual(figure.value as? String, "背面")
        capture("mochi-back")
        figure.tap()
        XCTAssertEqual(figure.value as? String, "正面")
        XCTAssertTrue(app.buttons["startWorkout"].isHittable)
        app.openProfile()
        XCTAssertTrue(app.descendants(matching: .any)["profileAvatarSlot"].firstMatch.waitForExistence(timeout: 5))
        app.closeProfile()
        app.tabBars.buttons["运动"].tap()
        XCTAssertTrue(waitForFront())
    }

    @MainActor func testGreetingStopsWhenLeavingHomeForProfile() {
        let app = launch()
        let figure = app.descendants(matching: .any)["homeMochi"].firstMatch
        func waitFor(_ value: String) -> Bool {
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: figure)
            return XCTWaiter.wait(for: [ready], timeout: 12) == .completed
        }
        XCTAssertTrue(waitFor("正面"))
        figure.tap()
        XCTAssertTrue(waitFor("正面，正在问候"))
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = "Lymma-mochi-greet"
        image.lifetime = .keepAlways
        add(image)
        app.openProfile()
        app.buttons["profileAvatarSlot"].tap()
        app.buttons["previewCharacter-12"].tap()
        app.buttons["closeCharacters"].tap()
        app.closeProfile()
        app.tabBars.buttons["运动"].tap()
        XCTAssertTrue(waitFor("正面"))
        XCTAssertTrue(app.buttons["startWorkout"].isHittable)
    }

    @MainActor func testGreetingSettlesAndRightProfileReturns() async throws {
        let app = launch()
        let figure = app.descendants(matching: .any)["homeMochi"].firstMatch
        let front = NSPredicate(format: "value == %@", "正面")
        let ready = XCTNSPredicateExpectation(predicate: front, object: figure)
        await fulfillment(of: [ready], timeout: 12)
        figure.tap()
        XCTAssertEqual(figure.value as? String, "正面，正在问候")
        try await Task.sleep(for: .seconds(1.3))
        let greeting = XCTAttachment(screenshot: app.screenshot())
        greeting.name = "Lymma-mochi-wave"
        greeting.lifetime = .keepAlways
        add(greeting)
        let settled = XCTNSPredicateExpectation(predicate: front, object: figure)
        await fulfillment(of: [settled], timeout: 6)
        let start = figure.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let middle = figure.coordinate(withNormalizedOffset: CGVector(dx: 0.625, dy: 0.5))
        start.press(forDuration: 0.15, thenDragTo: middle, withVelocity: .slow, thenHoldForDuration: 0.2)
        let oblique = XCTAttachment(screenshot: app.screenshot())
        oblique.name = "Lymma-mochi-45-right"
        oblique.lifetime = .keepAlways
        add(oblique)
        start.press(forDuration: 0.15, thenDragTo: middle, withVelocity: .slow, thenHoldForDuration: 0.2)
        XCTAssertEqual(figure.value as? String, "右侧面")
        let right = XCTAttachment(screenshot: app.screenshot())
        right.name = "Lymma-mochi-right"
        right.lifetime = .keepAlways
        add(right)
        figure.tap()
        let returned = XCTNSPredicateExpectation(predicate: front, object: figure)
        await fulfillment(of: [returned], timeout: 3)
        figure.tap()
        XCTAssertEqual(figure.value as? String, "正面，正在问候")
        try await Task.sleep(for: .milliseconds(650))
        figure.tap()
        XCTAssertEqual(figure.value as? String, "正面")
        XCTAssertTrue(app.buttons["startWorkout"].isHittable)
    }

    @MainActor func testRoomScheduledActivities() {
        for (hour, value, name) in [(7, "晨间伸展", "morning"), (12, "坐在电脑前", "game"),
                                    (18, "举哑铃", "weights"), (19, "看窗外", "window")] {
            let app = launch(hour: hour)
                let room = app.descendants(matching: .any)["homeMochi"].firstMatch
            XCTAssertEqual(room.value as? String, value)
            let image = XCTAttachment(screenshot: app.screenshot())
            image.name = "Lymma-scheduled-" + name
            image.lifetime = .keepAlways
            add(image)
        }
    }

    @MainActor func testRopeIsReachable() {
        let app = launch()
        let room = app.descendants(matching: .any)["homeMochi"].firstMatch
        let rope = room.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.74))
        XCTAssertFalse(app.buttons["homeLogin"].exists)
        rope.tap()
        XCTAssertEqual(room.value as? String, "跳绳")
    }

    @MainActor func testRoomActivitiesAndQuietSleep() {
        let app = launch(hour: 23)
        let room = app.descendants(matching: .any)["homeMochi"].firstMatch
        func check(_ value: String, _ name: String) {
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: room)
            XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 12), .completed, value)
            let image = XCTAttachment(screenshot: app.screenshot())
            image.name = "Lymma-room-" + name
            image.lifetime = .keepAlways
            add(image)
        }
        func tap(_ x: CGFloat, _ y: CGFloat) {
            room.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)).tap()
        }
        check("睡觉", "asleep")
        XCTAssertFalse(app.buttons["changeCharacter"].exists)
        tap(0.27, 0.49)
        XCTAssertEqual(room.value as? String, "睡觉")
        tap(0.80, 0.49)
        check("举哑铃", "weights")
        tap(0.16, 0.68)
        check("坐在电脑前", "game")
        XCTAssertFalse(app.buttons["returnFromArcade"].exists)
        tap(0.29, 0.74)
        check("正面", "returned")
        tap(0.75, 0.74)
        check("跳绳", "skipping")
        tap(0.51, 0.57)
        check("正面", "landed")
        tap(0.24, 0.21)
        check("看窗外", "window")
        tap(0.52, 0.85)
        check("正面", "mat")
        tap(0.30, 0.453)
        check("睡觉", "bed")
        tap(0.16, 0.64)
        check("坐在电脑前", "bed-to-desk")
        tap(0.75, 0.74)
        check("跳绳", "desk-to-skip")
        XCTAssertTrue(app.buttons["startWorkout"].isHittable)
    }

    @MainActor func testEnergyAndPlanGoals() {
        let app = launch()
        XCTAssertFalse(app.staticTexts["站姿提踵"].exists)
        XCTAssertFalse(app.staticTexts["示例"].exists)
        app.openHealthTools()
        app.buttons["周计划"].tap()
        XCTAssertTrue(app.buttons["weekGoals"].label.contains("500"))
        app.buttons["weekGoals"].tap()
        let field = app.textFields["calorieGoal"]
        XCTAssertTrue(field.waitForExistence(timeout: 6))
        replaceNumber(app, field: field, with: "670")
        app.buttons["五分化"].tap()
        app.buttons["applyGoals"].tap()
        XCTAssertTrue(app.buttons["weekGoals"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["weekGoals"].label.contains("670"))
        XCTAssertTrue(app.buttons["weekGoals"].label.contains("五分化"))
        app.buttons["editEnergy"].tap()
        let amount = app.textFields["calorieReading"]
        XCTAssertTrue(amount.waitForExistence(timeout: 4))
        amount.tap()
        amount.typeText("0")
        app.buttons["applyReading"].tap()
        XCTAssertTrue(app.buttons["weekGoals"].waitForExistence(timeout: 5))
        let energy = app.buttons["editEnergy"]
        XCTAssertEqual(energy.value as? String, "335 大卡")
        energy.tap()
        XCTAssertTrue(amount.waitForExistence(timeout: 4))
        XCTAssertEqual(amount.value as? String, "0")
    }

    @MainActor func testReadOnlyDateAndHistoryInProfile() {
        let app = launch()
        XCTAssertFalse(app.buttons["homeLogin"].exists)
        XCTAssertFalse(app.buttons["dismissLoginBanner"].exists)
        let room = app.descendants(matching: .any)["homeMochi"].firstMatch
        XCTAssertTrue(room.waitForExistence(timeout: 5))
        XCTAssertLessThanOrEqual(room.frame.maxY, app.buttons["mochi.preview"].frame.minY)
        XCTAssertTrue(app.buttons["startWorkout"].isHittable)
        let date = app.descendants(matching: .any)["homeDate"]
        XCTAssertTrue(date.waitForExistence(timeout: 4))
        let brand = app.images["homeBrand"]
        XCTAssertTrue(brand.exists)
        XCTAssertEqual(brand.label, "Lymma")
        XCTAssertGreaterThan(brand.frame.height, 24)
        XCTAssertLessThanOrEqual(brand.frame.maxX, date.frame.minX)
        XCTAssertEqual(brand.frame.midY, date.frame.midY, accuracy: 2)
        XCTAssertFalse(app.buttons["homeBrand"].exists)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 EEE"
        XCTAssertEqual(date.label, formatter.string(from: .now))
        XCTAssertGreaterThan(date.frame.midX, app.frame.midX)
        XCTAssertFalse(app.buttons["homeDate"].exists)
        XCTAssertFalse(app.buttons["history"].exists)
        XCTAssertFalse(app.buttons["训练记录"].exists)
        for id in ["todayWeather", "energyReading", "weeklyProgress", "homeWater", "planDirection"] {
            XCTAssertFalse(app.descendants(matching: .any)[id].exists)
        }
        let mic = app.buttons["mochi.microphone"]
        XCTAssertTrue(mic.isHittable)
        XCTAssertLessThan(app.buttons["mochi.write"].frame.midX, mic.frame.midX)
        XCTAssertGreaterThan(app.buttons["startWorkout"].frame.midX, mic.frame.midX)
        XCTAssertLessThan(mic.frame.maxY, app.tabBars.firstMatch.frame.minY)
        XCTAssertFalse(app.buttons["手动记录"].exists)
        XCTAssertFalse(app.buttons["startManual"].exists)
        XCTAssertFalse(app.buttons["editGoal"].exists)
        XCTAssertFalse(app.buttons["editEnergy"].exists)
        app.openProfile()
        app.buttons["profileHistory"].tap()
        XCTAssertTrue(app.staticTexts["暂无本机记录"].waitForExistence(timeout: 4))
    }

    @MainActor func testWorkoutMenuStaysOnHomeAndIsolatesBothWatchRequests() {
        continueAfterFailure = false
        let app = launch()
        let start = app.buttons["startWorkout"]
        XCTAssertEqual(start.label, "开练")
        for (choice, mode) in [("开始训练", "力量训练"), ("开始跑步", "跑步")] {
            start.tap()
            XCTAssertTrue(app.buttons["开始训练"].waitForExistence(timeout: 5))
            XCTAssertTrue(app.buttons["开始跑步"].isHittable)
            XCTAssertFalse(app.buttons["步行"].exists)
            XCTAssertFalse(app.navigationBars["动作准备"].exists)
            if choice == "开始训练" {
                let shot = XCTAttachment(screenshot: app.screenshot())
                shot.name = "Lymma-WorkoutMenu"
                shot.lifetime = .keepAlways
                add(shot)
            }
            app.buttons[choice].tap()
            let alert = app.alerts.firstMatch
            XCTAssertTrue(alert.waitForExistence(timeout: 5))
            XCTAssertTrue(alert.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", mode)).firstMatch.exists)
            alert.buttons["知道了"].tap()
            XCTAssertTrue(start.wait(for: \.isHittable, toEqual: true, timeout: 5))
            XCTAssertTrue(app.tabBars.buttons["运动"].isSelected)
            XCTAssertTrue(app.buttons["mochi.write"].exists)
        }
    }
}
