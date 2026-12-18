import XCTest

final class FrontendTests: XCTestCase {
    @MainActor private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-test-journal", UUID().uuidString, "-AppleLanguages", "(zh-Hans)"]
        app.launch()
        return app
    }

    @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = "Lymma-" + name
        image.lifetime = .keepAlways
        add(image)
    }

    @MainActor func testTabScreensAndCameraPreview() {
        let app = launch()
        XCTAssertTrue(app.buttons["startWorkout"].waitForExistence(timeout: 10))
        for (index, tab) in ["首页", "运动", "社群", "我的"].enumerated() {
            let button = app.tabBars.buttons[tab]
            button.tap()
            XCTAssertTrue(button.isSelected)
            capture(app, String(index))
        }
        app.tabBars.buttons["首页"].tap()
        app.buttons["startWorkout"].tap()
        app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "高抬腿")).firstMatch.tap()
        let preview = app.buttons["previewCamera"]
        XCTAssertTrue(preview.waitForExistence(timeout: 4))
        if !preview.isHittable { app.swipeUp() }
        preview.tap()
        XCTAssertTrue(app.buttons["模拟多人入镜"].waitForExistence(timeout: 5))
        let exitButton = app.buttons["退出"]
        XCTAssertLessThanOrEqual(app.staticTexts["正在计次"].frame.maxY, exitButton.frame.minY)
        capture(app, "camera")
        let mute = app.buttons["previewMute"]
        XCTAssertEqual(mute.label, "静音")
        mute.tap()
        XCTAssertTrue(mute.wait(for: \.label, toEqual: "取消静音", timeout: 3))
        app.buttons["模拟多人入镜"].tap()
        let paused = app.staticTexts["已暂停计数，画面中有多人"]
        XCTAssertTrue(paused.waitForExistence(timeout: 3))
        XCTAssertLessThanOrEqual(paused.frame.maxY, exitButton.frame.minY)
        capture(app, "camera-paused")
        app.buttons["模拟恢复并完成第 7 次"].tap()
        app.buttons["结束并核对"].tap()
        XCTAssertEqual(app.textFields["reps"].value as? String, "7")
        capture(app, "review")
        app.buttons["结束演示"].tap()
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["savedSet"].exists)
    }

    @MainActor func testCameraUsesSelectedExercise() {
        let app = launch()
        XCTAssertTrue(app.tabBars.buttons["运动"].waitForExistence(timeout: 10))
        app.tabBars.buttons["运动"].tap()
        app.buttons["chooseCamera"].tap()
        app.buttons["单臂划船"].tap()
        XCTAssertTrue(app.navigationBars["动作准备"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["单臂划船"].exists)
        let preview = app.buttons["previewCamera"]
        if !preview.isHittable { app.swipeUp() }
        preview.tap()
        XCTAssertTrue(app.buttons["模拟多人入镜"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["单臂划船"].exists)
    }

    @MainActor func testLibraryAndCart() {
        let app = launch()
        XCTAssertTrue(app.tabBars.buttons["运动"].waitForExistence(timeout: 10))
        app.tabBars.buttons["运动"].tap()
        XCTAssertTrue(app.buttons["openCart"].isHittable)
        app.buttons["有氧"].tap()
        XCTAssertTrue(app.buttons["add.rope"].exists)
        XCTAssertFalse(app.buttons["add.curl"].exists)
        capture(app, "cardio")
        app.buttons["常用"].tap()
        let search = app.textFields["exerciseSearch"]
        search.tap()
        search.typeText("肩")
        XCTAssertTrue(app.buttons["add.raise"].exists)
        XCTAssertFalse(app.buttons["add.curl"].exists)
        app.buttons["clearSearch"].tap()
        app.buttons["add.curl"].tap()
        app.buttons["add.press"].tap()
        let cart = app.buttons["openCart"]
        XCTAssertTrue(cart.isHittable)
        XCTAssertEqual(cart.value as? String, "2 个动作")
        app.swipeUp()
        let last = app.buttons["add.highKnees"]
        XCTAssertTrue(last.waitForExistence(timeout: 4))
        XCTAssertTrue(last.isHittable)
        XCTAssertLessThanOrEqual(last.frame.maxY, cart.frame.minY)
        XCTAssertLessThanOrEqual(cart.frame.maxY, app.tabBars.firstMatch.frame.minY)
        capture(app, "library-end")
        cart.tap()
        XCTAssertTrue(app.buttons["acceptOrder"].waitForExistence(timeout: 4))
        app.buttons["acceptOrder"].tap()
        XCTAssertFalse(app.buttons["acceptOrder"].exists)
    }

    @MainActor func testCommunityAndProfile() {
        let app = launch()
        XCTAssertTrue(app.tabBars.buttons["社群"].waitForExistence(timeout: 10))
        app.tabBars.buttons["社群"].tap()
        XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "示例")).firstMatch.exists)
        let like = app.buttons["like.studio"]
        XCTAssertTrue(like.waitForExistence(timeout: 4))
        XCTAssertTrue(like.isHittable)
        like.tap()
        XCTAssertTrue(like.wait(for: \.label, toEqual: "取消点赞", timeout: 3))
        XCTAssertEqual(like.value as? String, "13 个赞")
        like.tap()
        XCTAssertTrue(like.wait(for: \.label, toEqual: "点赞", timeout: 3))
        let bookmark = app.buttons["bookmark.studio"]
        bookmark.tap()
        XCTAssertTrue(bookmark.wait(for: \.label, toEqual: "取消收藏", timeout: 3))
        app.buttons["bookmarksOnly"].tap()
        XCTAssertTrue(like.isHittable)
        XCTAssertFalse(app.buttons["like.morning"].exists)
        app.buttons["bookmarksOnly"].tap()
        app.buttons["newPost"].tap()
        XCTAssertTrue(app.buttons["取消"].waitForExistence(timeout: 3))
        app.buttons["取消"].tap()
        app.tabBars.buttons["我的"].tap()
        app.buttons["profileHistory"].tap()
        XCTAssertTrue(app.staticTexts["暂无本机记录"].waitForExistence(timeout: 5))
    }
}
