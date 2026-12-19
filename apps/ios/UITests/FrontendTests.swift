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

    @MainActor func testFirstRowsReplaceTabTitles() {
        let app = launch()
        let logo = app.staticTexts["Lymma"]
        XCTAssertTrue(logo.waitForExistence(timeout: 10))
        let top = logo.frame.minY

        func checkRow(_ tab: String, _ leading: XCUIElement, _ trailing: XCUIElement) {
            app.tabBars.buttons[tab].tap()
            XCTAssertTrue(leading.waitForExistence(timeout: 4))
            XCTAssertFalse(app.navigationBars[tab].exists)
            XCTAssertFalse(app.staticTexts[tab].exists)
            XCTAssertTrue(leading.isHittable)
            XCTAssertTrue(trailing.isHittable)
            // 首页字标提供同一设备下的安全区参考，不能在首行上方空出一条导航栏。
            XCTAssertLessThanOrEqual(leading.frame.minY, top + 20)
            XCTAssertTrue((leading.frame.minY...leading.frame.maxY).contains(trailing.frame.midY))
            XCTAssertLessThanOrEqual(leading.frame.maxX, trailing.frame.minX)
        }

        let search = app.textFields["exerciseSearch"]
        let plan = app.buttons["周计划"]
        checkRow("运动", search, plan)
        plan.tap()
        XCTAssertTrue(app.buttons["weekGoals"].waitForExistence(timeout: 4))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(search.waitForExistence(timeout: 4))

        checkRow("社群", app.buttons["好友"], app.buttons["bookmarksOnly"])
        for name in ["好友", "社区"] {
            XCTAssertGreaterThanOrEqual(app.buttons[name].frame.width, 44)
        }
        XCTAssertTrue(app.buttons["newPost"].isHittable)
        let gear = app.buttons["profileSettings"]
        checkRow("我的", app.buttons["profileIdentity"], gear)
        gear.tap()
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 4))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(gear.waitForExistence(timeout: 4))
        XCTAssertFalse(app.navigationBars["我的"].exists)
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

    @MainActor func testTrainingStoriesAndComments() throws {
        let app = launch()
        let community = app.tabBars.buttons["社群"]
        XCTAssertTrue(community.waitForExistence(timeout: 10))
        community.tap()
        let gym = app.buttons["post.studio"]
        guard gym.waitForExistence(timeout: 5) else {
            XCTFail("未找到训练分享入口")
            return
        }
        let run = app.buttons["post.morning"]
        XCTAssertLessThan(gym.frame.maxX, run.frame.minX)
        XCTAssertEqual(gym.frame.minY, run.frame.minY, accuracy: 2)
        XCTAssertNotEqual(app.buttons["post.climb"].frame.minY, app.buttons["post.swim"].frame.minY)
        capture(app, "feed")
        gym.tap()
        XCTAssertTrue(app.staticTexts["detail.studio"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["detail.studio"].label.contains("单臂划船"))
        capture(app, "post")
        app.buttons["like.studio"].tap()
        app.buttons["writeComment"].tap()
        let submit = app.buttons["submitComment"]
        XCTAssertTrue(submit.waitForExistence(timeout: 4))
        XCTAssertFalse(submit.isEnabled)
        app.typeText("Morning club")
        submit.tap()
        XCTAssertTrue(app.staticTexts["Morning club"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(gym.waitForExistence(timeout: 4))
        XCTAssertEqual(app.buttons["like.studio"].value as? String, "13 个赞")
        run.tap()
        XCTAssertTrue(app.staticTexts["detail.morning"].waitForExistence(timeout: 4))
        capture(app, "run")
        app.buttons["bookmark.morning"].tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["bookmarksOnly"].tap()
        run.tap()
        app.buttons["bookmark.morning"].tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.staticTexts["暂无收藏"].waitForExistence(timeout: 5))
        app.buttons["bookmarksOnly"].tap()
    }

    @MainActor func testFriendAndCommunityFeeds() {
        let app = launch()
        XCTAssertTrue(app.tabBars.buttons["社群"].waitForExistence(timeout: 10))
        app.tabBars.buttons["社群"].tap()
        let friends = app.buttons["好友"]
        let community = app.buttons["社区"]
        guard friends.waitForExistence(timeout: 4), community.exists else {
            XCTFail("应显示好友与社区两个分区")
            return
        }
        XCTAssertTrue(community.isSelected)
        let studio = app.buttons["post.studio"]
        let jog = app.buttons["post.jog"]
        XCTAssertTrue(studio.isHittable)
        XCTAssertFalse(jog.exists)
        let firstRowY = studio.frame.minY
        capture(app, "community")
        friends.tap()
        XCTAssertTrue(jog.waitForExistence(timeout: 4))
        XCTAssertTrue(friends.isSelected)
        XCTAssertFalse(studio.exists)
        let ball = app.buttons["post.table"]
        XCTAssertLessThan(jog.frame.maxX, ball.frame.minX)
        XCTAssertGreaterThan(jog.frame.height, ball.frame.height)
        XCTAssertTrue(app.buttons["post.trail"].exists)
        capture(app, "friends")
        XCTAssertEqual(jog.frame.minY, firstRowY, accuracy: 2)
        jog.tap()
        XCTAssertTrue(app.staticTexts["detail.jog"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["detail.jog"].label.contains("操场"))
        capture(app, "friends-story")
        app.buttons["bookmark.jog"].tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["bookmarksOnly"].tap()
        XCTAssertTrue(jog.isHittable)
        XCTAssertFalse(ball.exists)
        community.tap()
        XCTAssertTrue(app.staticTexts["暂无收藏"].waitForExistence(timeout: 4))
        XCTAssertFalse(jog.exists)
        app.buttons["bookmarksOnly"].tap()
        XCTAssertTrue(studio.isHittable)
        friends.tap()
        app.buttons["newPost"].tap()
        app.descendants(matching: .any)["postBody"].firstMatch.tap()
        app.typeText("Track night")
        app.buttons["previewPost"].tap()
        let confirm = app.buttons["confirmPost"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 4))
        XCTAssertEqual(confirm.label, "添加到好友动态")
        confirm.tap()
        let note = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "Track night")).firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 4))
        XCTAssertTrue(note.isHittable)
        community.tap()
        XCTAssertFalse(note.exists)
        friends.tap()
        XCTAssertTrue(note.isHittable)
    }

    @MainActor func testPublishPreviewAndHide() {
        let app = launch()
        XCTAssertTrue(app.tabBars.buttons["社群"].waitForExistence(timeout: 10))
        app.tabBars.buttons["社群"].tap()
        app.buttons["newPost"].tap()
        let preview = app.buttons["previewPost"]
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        XCTAssertFalse(preview.isEnabled)
        let cover = app.buttons["江边晨跑"]
        cover.tap()
        XCTAssertTrue(cover.isSelected)
        XCTAssertFalse(preview.isEnabled)
        let body = app.descendants(matching: .any)["postBody"].firstMatch
        body.tap()
        app.typeText("Morning ride")
        preview.tap()
        XCTAssertTrue(app.buttons["confirmPost"].waitForExistence(timeout: 4))
        XCTAssertEqual(app.buttons["confirmPost"].label, "添加到社区")
        capture(app, "preview-with-photo")
        app.buttons["修改"].tap()
        XCTAssertTrue(preview.waitForExistence(timeout: 4))
        XCTAssertTrue(cover.isSelected)
        cover.tap()
        XCTAssertFalse(cover.isSelected)
        preview.tap()
        app.buttons["confirmPost"].tap()
        let newPost = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "Morning ride")).firstMatch
        XCTAssertTrue(newPost.waitForExistence(timeout: 5))
        newPost.tap()
        XCTAssertTrue(app.staticTexts["暂无评论"].waitForExistence(timeout: 4))
        app.buttons["postOptions"].tap()
        app.buttons["隐藏这条动态"].tap()
        XCTAssertTrue(app.buttons["post.studio"].waitForExistence(timeout: 5))
        XCTAssertFalse(newPost.exists)
    }

    @MainActor func testScrolledStoryReturnsInPlace() {
        let app = launch()
        XCTAssertTrue(app.tabBars.buttons["社群"].waitForExistence(timeout: 10))
        app.tabBars.buttons["社群"].tap()
        let card = app.buttons["post.tennis"]
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        app.swipeUp()
        XCTAssertTrue(card.isHittable)
        for control in ["好友", "社区", "bookmarksOnly", "newPost"] {
            XCTAssertTrue(app.buttons[control].isHittable, control)
        }
        capture(app, "feed-bottom")
        let before = card.frame.minY
        card.tap()
        XCTAssertTrue(app.staticTexts["detail.tennis"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["detail.tennis"].label.contains("发球落点"))
        app.buttons["writeComment"].tap()
        app.buttons["取消"].tap()
        XCTAssertTrue(app.staticTexts["暂无评论"].waitForExistence(timeout: 4))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(card.waitForExistence(timeout: 4))
        capture(app, "feed-return")
        XCTAssertEqual(card.frame.minY, before, accuracy: 3)
    }

    @MainActor func testProfileShowcase() {
        let app = launch()
        XCTAssertTrue(app.tabBars.buttons["我的"].waitForExistence(timeout: 10))
        app.tabBars.buttons["我的"].tap()
        let badges = app.buttons["profileBadges"]
        guard badges.waitForExistence(timeout: 5) else {
            XCTFail("没有找到徽章库入口")
            return
        }
        let slot = app.descendants(matching: .any)["profileAvatarSlot"].firstMatch
        let identity = app.buttons["profileIdentity"]
        XCTAssertTrue(identity.isHittable)
        XCTAssertLessThan(identity.frame.maxY, slot.frame.minY)
        XCTAssertEqual(slot.label, "我的形象")
        XCTAssertFalse(app.buttons["我的形象"].exists)
        XCTAssertEqual(slot.frame.width, slot.frame.height, accuracy: 1)
        XCTAssertEqual(badges.frame.width, badges.frame.height, accuracy: 1)
        XCTAssertEqual(slot.frame.width, badges.frame.width, accuracy: 1)
        if slot.frame.width < app.frame.width / 2 {
            XCTAssertEqual(slot.frame.minY, badges.frame.minY, accuracy: 1)
            XCTAssertLessThan(slot.frame.maxX, badges.frame.minX)
        } else {
            XCTAssertLessThan(slot.frame.maxY, badges.frame.minY)
        }
        capture(app, "profile")
        if !badges.isHittable { app.swipeUp() }
        badges.tap()
        XCTAssertTrue(app.navigationBars["徽章库"].waitForExistence(timeout: 4))
        capture(app, "badges")
        for title in ["初露锋芒", "冲过终点"] {
            let tile = app.buttons[title]
            for _ in 0..<10 {
                if tile.exists && tile.isHittable { break }
                app.swipeUp()
            }
            XCTAssertTrue(tile.isHittable)
            XCTAssertGreaterThanOrEqual(tile.frame.height, 44)
            tile.tap()
            let close = app.buttons["closeBadge"]
            XCTAssertTrue(close.waitForExistence(timeout: 4))
            XCTAssertTrue(app.staticTexts[title].exists)
            if title == "初露锋芒" { capture(app, "badge") }
            close.tap()
            XCTAssertTrue(close.waitForNonExistence(timeout: 4))
            XCTAssertTrue(tile.isHittable)
        }
        app.navigationBars.buttons.firstMatch.tap()
        let settings = app.buttons["profileSettings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 4))
        settings.tap()
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 4))
    }

    @MainActor func testCommunityAndProfile() {
        let app = launch()
        XCTAssertTrue(app.tabBars.buttons["社群"].waitForExistence(timeout: 10))
        app.tabBars.buttons["社群"].tap()
        XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "示例")).firstMatch.exists)
        let like = app.buttons["like.studio"]
        XCTAssertTrue(like.waitForExistence(timeout: 4))
        XCTAssertTrue(like.isHittable)
        capture(app, "community-size")
        like.tap()
        XCTAssertTrue(like.wait(for: \.label, toEqual: "取消点赞", timeout: 3))
        XCTAssertEqual(like.value as? String, "13 个赞")
        like.tap()
        XCTAssertTrue(like.wait(for: \.label, toEqual: "点赞", timeout: 3))
        let card = app.buttons["post.studio"]
        XCTAssertTrue(card.isHittable)
        card.tap()
        XCTAssertTrue(app.staticTexts["detail.studio"].waitForExistence(timeout: 5))
        let bookmark = app.buttons["bookmark.studio"]
        capture(app, "post-size")
        XCTAssertTrue(bookmark.isHittable)
        bookmark.tap()
        XCTAssertTrue(bookmark.wait(for: \.label, toEqual: "取消收藏", timeout: 3))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(card.waitForExistence(timeout: 4))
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
