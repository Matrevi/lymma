import XCTest

final class FrontendTests: XCTestCase {
    @MainActor private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-test-journal", UUID().uuidString, "-preview-content", "-AppleLanguages", "(zh-Hans)"]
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
        let logo = app.images["homeBrand"]
        XCTAssertTrue(logo.waitForExistence(timeout: 10))
        XCTAssertEqual(logo.label, "Lymma")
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

        let month = app.buttons["sportMonth"]
        let plan = app.buttons["周计划"]
        checkRow("运动", month, plan)
        plan.tap()
        XCTAssertTrue(app.buttons["weekGoals"].waitForExistence(timeout: 4))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(month.waitForExistence(timeout: 4))

        checkRow("社群", app.buttons["关注"], app.buttons["myPosts"])
        XCTAssertTrue(app.buttons["communityChat"].isHittable)
        XCTAssertFalse(app.buttons["bookmarksOnly"].exists)
        for name in ["关注", "推荐", "圈子"] {
            XCTAssertGreaterThanOrEqual(app.buttons[name].frame.width, 44)
        }
        XCTAssertTrue(app.buttons["newPost"].isHittable)
        let gear = app.buttons["profileSettings"]
        checkRow("我的", app.buttons["profileAccount"], gear)
        gear.tap()
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 4))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(gear.waitForExistence(timeout: 4))
        XCTAssertFalse(app.navigationBars["我的"].exists)
    }

    @MainActor func testTabScreensAndCameraPreview() {
        let app = launch()
        XCTAssertTrue(app.buttons["startWorkout"].waitForExistence(timeout: 10))
        for (index, tab) in ["首页", "运动", "饮食", "社群", "我的"].enumerated() {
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
        app.buttons["openLibrary"].tap()
        XCTAssertTrue(app.buttons["openCart"].waitForExistence(timeout: 5))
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
        XCTAssertFalse(app.buttons["add.curl"].isEnabled)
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
        let like = app.buttons["like.studio"]
        let previous = like.value as? String
        like.tap()
        XCTAssertTrue(like.isSelected)
        XCTAssertNotEqual(like.value as? String, previous)
        like.tap()
        XCTAssertFalse(like.isSelected)
        XCTAssertEqual(like.value as? String, previous)
        like.tap()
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
        run.tap()
        XCTAssertTrue(app.buttons["bookmark.morning"].isSelected)
        app.buttons["bookmark.morning"].tap()
        XCTAssertFalse(app.buttons["bookmark.morning"].isSelected)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(run.isHittable)
    }

    @MainActor func testFollowingAndRecommendations() {
        let app = launch()
        XCTAssertTrue(app.tabBars.buttons["社群"].waitForExistence(timeout: 10))
        app.tabBars.buttons["社群"].tap()
        let following = app.buttons["关注"]
        let recommended = app.buttons["推荐"]
        guard following.waitForExistence(timeout: 4), recommended.exists, app.buttons["圈子"].exists else {
            XCTFail("应显示关注、推荐和圈子")
            return
        }
        XCTAssertTrue(recommended.isSelected)
        let studio = app.buttons["post.studio"]
        let jog = app.buttons["post.jog"]
        XCTAssertTrue(studio.isHittable)
        XCTAssertFalse(jog.exists)
        let firstRowY = studio.frame.minY
        capture(app, "recommended")
        following.tap()
        XCTAssertTrue(jog.waitForExistence(timeout: 4))
        XCTAssertTrue(following.isSelected)
        XCTAssertFalse(studio.exists)
        let ball = app.buttons["post.table"]
        XCTAssertLessThan(jog.frame.maxX, ball.frame.minX)
        XCTAssertGreaterThan(jog.frame.height, ball.frame.height)
        XCTAssertTrue(app.buttons["post.trail"].exists)
        capture(app, "following")
        XCTAssertEqual(jog.frame.minY, firstRowY, accuracy: 2)
        jog.tap()
        XCTAssertTrue(app.staticTexts["detail.jog"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["detail.jog"].label.contains("操场"))
        capture(app, "following-story")
        app.buttons["bookmark.jog"].tap()
        XCTAssertTrue(app.buttons["bookmark.jog"].isSelected)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(jog.isHittable)
        XCTAssertTrue(ball.exists)
        recommended.tap()
        XCTAssertFalse(jog.exists)
        XCTAssertTrue(studio.isHittable)
        following.tap()
        app.buttons["newPost"].tap()
        app.descendants(matching: .any)["postBody"].firstMatch.tap()
        app.typeText("Track night")
        app.buttons["previewPost"].tap()
        let confirm = app.buttons["confirmPost"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 4))
        XCTAssertEqual(confirm.label, "完成")
        confirm.tap()
        let note = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "Track night")).firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 4))
        XCTAssertTrue(note.isHittable)
        recommended.tap()
        XCTAssertFalse(note.exists)
        following.tap()
        XCTAssertTrue(note.isHittable)
    }

    @MainActor func testFollowFromRecommendation() {
        let app = launch()
        XCTAssertTrue(app.tabBars.buttons["社群"].waitForExistence(timeout: 10))
        app.tabBars.buttons["社群"].tap()
        let studio = app.buttons["post.studio"]
        studio.tap()
        let follow = app.buttons["followAuthor"]
        XCTAssertTrue(follow.waitForExistence(timeout: 4))
        XCTAssertFalse(follow.isSelected)
        follow.tap()
        XCTAssertTrue(follow.isSelected)
        XCTAssertEqual(follow.label, "取消关注")
        app.buttons["bookmark.studio"].tap()
        XCTAssertTrue(app.buttons["bookmark.studio"].isSelected)
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["关注"].tap()
        XCTAssertTrue(studio.isHittable)
        XCTAssertTrue(app.buttons["post.tennis"].exists)
        studio.tap()
        XCTAssertTrue(app.buttons["bookmark.studio"].isSelected)
        XCTAssertTrue(follow.isSelected)
        follow.tap()
        XCTAssertTrue(app.staticTexts["detail.studio"].exists)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["post.jog"].waitForExistence(timeout: 4))
        XCTAssertFalse(studio.exists)
        XCTAssertFalse(app.buttons["post.tennis"].exists)
        app.buttons["推荐"].tap()
        XCTAssertTrue(studio.isHittable)
        XCTAssertTrue(app.buttons["post.tennis"].exists)
    }

    @MainActor func testCircleMembershipAndStories() {
        let app = launch()
        XCTAssertTrue(app.tabBars.buttons["社群"].waitForExistence(timeout: 10))
        app.tabBars.buttons["社群"].tap()
        app.buttons["圈子"].tap()
        let cycling = app.buttons["circle.cycling"]
        let sport = app.buttons["circle.running"]
        let joined = app.buttons["joinedOnly"]
        guard cycling.waitForExistence(timeout: 5), sport.exists else {
            XCTFail("未找到骑行和夜跑圈")
            return
        }
        XCTAssertFalse(app.buttons["circle.sprint"].exists)
        XCTAssertFalse(app.buttons["circle.climb"].exists)
        XCTAssertTrue(app.buttons["circle.racket"].exists)
        XCTAssertTrue(app.buttons["circle.strength"].exists)
        XCTAssertFalse(app.buttons["newPost"].exists)
        XCTAssertTrue(app.buttons["圈子"].isSelected)
        XCTAssertTrue(app.staticTexts["运动圈"].waitForExistence(timeout: 4))
        capture(app, "circles")
        joined.tap()
        XCTAssertTrue(app.staticTexts["还没有加入圈子"].waitForExistence(timeout: 4))
        app.buttons["查看全部圈子"].tap()
        cycling.tap()
        let membership = app.buttons["circleMembership"]
        XCTAssertTrue(membership.waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["post.coast"].isHittable)
        capture(app, "circle-feed")
        app.buttons["communityChat"].tap()
        XCTAssertTrue(app.buttons["strangerMessages"].waitForExistence(timeout: 4))
        app.buttons["closeChat"].tap()
        XCTAssertTrue(membership.waitForExistence(timeout: 4))
        membership.tap()
        XCTAssertTrue(membership.isSelected)
        app.buttons["post.coast"].tap()
        XCTAssertTrue(app.staticTexts["detail.coast"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["followAuthor"].isSelected)
        app.navigationBars.buttons.firstMatch.tap()
        app.navigationBars.buttons.firstMatch.tap()
        joined.tap()
        XCTAssertTrue(cycling.isHittable)
        XCTAssertFalse(sport.exists)
        cycling.tap()
        membership.tap()
        app.alerts.buttons["取消"].tap()
        XCTAssertTrue(membership.isSelected)
        membership.tap()
        app.alerts.buttons["退出圈子"].tap()
        XCTAssertFalse(membership.isSelected)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.staticTexts["还没有加入圈子"].waitForExistence(timeout: 4))
        joined.tap()
        sport.tap()
        XCTAssertTrue(app.buttons["post.jog"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["post.coast"].exists)
        app.buttons["post.jog"].tap()
        XCTAssertTrue(app.buttons["followAuthor"].isSelected)
        app.navigationBars.buttons.firstMatch.tap()
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(sport.isHittable)
    }

    @MainActor func testShareInOneCircle() {
        let app = launch()
        XCTAssertTrue(app.tabBars.buttons["社群"].waitForExistence(timeout: 10))
        app.tabBars.buttons["社群"].tap()
        app.buttons["圈子"].tap()
        app.buttons["circle.cycling"].tap()
        let newPost = app.buttons["newPost"]
        let confirm = app.buttons["confirmPost"]
        let note = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "New route")).firstMatch
        newPost.tap()
        let body = app.descendants(matching: .any)["postBody"].firstMatch
        body.tap()
        app.typeText("New route")
        app.buttons["saveDraft"].tap()
        app.alerts.buttons.firstMatch.tap()
        XCTAssertTrue(newPost.waitForExistence(timeout: 4))
        XCTAssertFalse(note.exists)
        newPost.tap()
        XCTAssertTrue(body.waitForExistence(timeout: 4))
        XCTAssertEqual(body.value as? String, "New route")
        app.buttons["previewPost"].tap()
        XCTAssertTrue(confirm.waitForExistence(timeout: 4))
        confirm.tap()
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        XCTAssertTrue(note.isHittable)
        note.tap()
        XCTAssertTrue(app.staticTexts["暂无评论"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["followAuthor"].exists)
        app.navigationBars.buttons.firstMatch.tap()
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["circle.running"].tap()
        XCTAssertFalse(note.exists)
        app.navigationBars.buttons.firstMatch.tap()
        for section in ["关注", "推荐"] {
            app.buttons[section].tap()
            XCTAssertFalse(note.exists)
        }
    }

    @MainActor func testPublishPreviewAndHide() {
        let app = launch()
        XCTAssertTrue(app.tabBars.buttons["社群"].waitForExistence(timeout: 10))
        app.tabBars.buttons["社群"].tap()
        app.buttons["newPost"].tap()
        let preview = app.buttons["previewPost"]
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        XCTAssertFalse(preview.isEnabled)
        XCTAssertTrue(app.buttons["addPhoto"].exists)
        let body = app.descendants(matching: .any)["postBody"].firstMatch
        body.tap()
        app.typeText("Morning ride")
        preview.tap()
        XCTAssertTrue(app.buttons["confirmPost"].waitForExistence(timeout: 4))
        XCTAssertEqual(app.buttons["confirmPost"].label, "完成")
        capture(app, "publish-preview")
        app.buttons["返回修改"].tap()
        XCTAssertTrue(preview.waitForExistence(timeout: 4))
        XCTAssertEqual(body.value as? String, "Morning ride")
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

    @MainActor func testCommunityChatRequestsAndMessages() {
        let app = launch()
        let tab = app.tabBars.buttons["社群"]
        XCTAssertTrue(tab.waitForExistence(timeout: 10))
        tab.tap()
        let chat = app.buttons["communityChat"]
        XCTAssertEqual(chat.value as? String, "有陌生人发来新消息")
        chat.tap()
        app.buttons["strangerMessages"].tap()
        app.buttons["accept.林川"].tap()
        app.buttons["decline.小鱼"].tap()
        XCTAssertFalse(app.buttons["accept.林川"].exists)
        XCTAssertFalse(app.buttons["decline.小鱼"].exists)
        app.navigationBars.buttons.firstMatch.tap()
        let conversation = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "林川")).firstMatch
        XCTAssertTrue(conversation.waitForExistence(timeout: 4))
        conversation.tap()
        app.descendants(matching: .any)["chatInput"].firstMatch.tap()
        app.typeText("Weekend ride")
        app.buttons["sendChat"].tap()
        XCTAssertTrue(app.staticTexts["Weekend ride"].waitForExistence(timeout: 4))
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["closeChat"].tap()
        XCTAssertTrue(chat.waitForExistence(timeout: 4))
        XCTAssertNotEqual(chat.value as? String, "有陌生人发来新消息")
    }

    @MainActor func testScrolledStoryReturnsInPlace() {
        let app = launch()
        XCTAssertTrue(app.tabBars.buttons["社群"].waitForExistence(timeout: 10))
        app.tabBars.buttons["社群"].tap()
        let card = app.buttons["post.tennis"]
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        app.swipeUp()
        XCTAssertTrue(card.isHittable)
        for control in ["关注", "推荐", "圈子", "myPosts", "communityChat", "newPost"] {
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

    @MainActor func testCharacterPicker() {
        let app = launch()
        XCTAssertTrue(app.descendants(matching: .any)["homeMochi"].firstMatch.waitForExistence(timeout: 12))
        XCTAssertFalse(app.buttons["changeCharacter"].exists)
        app.tabBars.buttons["我的"].tap()
        let change = app.buttons["profileAvatarSlot"]
        XCTAssertTrue(change.waitForExistence(timeout: 12))
        XCTAssertGreaterThanOrEqual(change.frame.width, 44)
        XCTAssertGreaterThanOrEqual(change.frame.height, 44)
        change.tap()
        let current = app.staticTexts["characterPreview"].firstMatch
        XCTAssertTrue(current.waitForExistence(timeout: 4))
        XCTAssertEqual(current.label, "墨驰，正在使用")
        let mochi = app.buttons["previewCharacter-0"]
        XCTAssertTrue(mochi.isHittable)
        XCTAssertEqual(mochi.label, "墨驰")
        XCTAssertTrue(mochi.isSelected)
        let first = app.buttons["previewCharacter-1"]
        XCTAssertTrue(first.isHittable)
        XCTAssertLessThan(mochi.frame.midX, first.frame.midX)
        capture(app, "characters")
        mochi.tap()
        XCTAssertTrue(mochi.isSelected)
        XCTAssertFalse(app.buttons["returnMochi"].exists)
        first.tap()
        XCTAssertEqual(current.label, "青柠，暂不可用")
        XCTAssertFalse(first.isSelected)
        XCTAssertTrue(mochi.isSelected)
        mochi.tap()
        XCTAssertEqual(current.label, "墨驰，正在使用")
        let last = app.buttons["previewCharacter-12"]
        if !last.isHittable { app.swipeUp() }
        last.tap()
        XCTAssertEqual(current.label, "蓝莓，暂不可用")
        XCTAssertFalse(last.isSelected)
        XCTAssertTrue(mochi.isSelected)
        capture(app, "character-preview")
        app.buttons["returnMochi"].tap()
        XCTAssertEqual(current.label, "墨驰，正在使用")
        first.tap()
        app.buttons["closeCharacters"].tap()
        XCTAssertTrue(change.waitForExistence(timeout: 5))
        let slot = app.buttons["profileAvatarSlot"]
        XCTAssertTrue(slot.waitForExistence(timeout: 5))
        XCTAssertEqual(slot.value as? String, "墨驰")
        capture(app, "profile-character")
        slot.tap()
        XCTAssertTrue(current.waitForExistence(timeout: 5))
        XCTAssertEqual(current.label, "墨驰，正在使用")
        XCTAssertTrue(mochi.isSelected)
        first.tap()
        XCTAssertTrue(mochi.isSelected)
        app.buttons["closeCharacters"].tap()
        XCTAssertTrue(slot.waitForExistence(timeout: 5))
        XCTAssertEqual(slot.value as? String, "墨驰")
        XCTAssertEqual(app.buttons["profileAccount"].label, "未登录，登录 Lymma")
        app.tabBars.buttons["首页"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["homeMochi"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["changeCharacter"].exists)
    }

    @MainActor func testTrainingYear() {
        let app = launch()
        XCTAssertTrue(app.tabBars.buttons["我的"].waitForExistence(timeout: 10))
        app.tabBars.buttons["我的"].tap()
        let year = Calendar(identifier: .gregorian).component(.year, from: Date.now) - 1
        let picker = app.buttons["trainingYearPicker"]
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["trainingYearTotal"].label, "已自律 0 天")
        let chart = app.buttons["trainingYearChart"]
        XCTAssertTrue(chart.isHittable)
        XCTAssertGreaterThanOrEqual(chart.frame.height, 44)
        XCTAssertGreaterThan(chart.frame.width, 4 * chart.frame.height)
        picker.tap()
        let previous = app.buttons["\(year) 年"].firstMatch
        XCTAssertTrue(previous.waitForExistence(timeout: 4))
        previous.tap()
        XCTAssertEqual(picker.value as? String, "\(year) 年")
        chart.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.5)).tap()
        let month = app.buttons["trainingMonthPicker"]
        XCTAssertTrue(month.waitForExistence(timeout: 4))
        XCTAssertTrue(month.label.contains("1 月"))
        month.tap()
        app.buttons["3 月"].firstMatch.tap()
        XCTAssertTrue(month.label.contains("3 月"))
        app.buttons["closeTrainingMonth"].tap()
        XCTAssertTrue(picker.waitForExistence(timeout: 4))
        XCTAssertEqual(picker.value as? String, "\(year) 年")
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
        let identity = app.buttons["profileAccount"]
        XCTAssertTrue(identity.isHittable)
        XCTAssertLessThan(identity.frame.maxY, slot.frame.minY)
        XCTAssertEqual(slot.label, "我的形象")
        XCTAssertEqual(slot.value as? String, "墨驰")
        XCTAssertTrue(app.buttons["profileAvatarSlot"].isHittable)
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
        let tiles = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'achievement-'"))
        XCTAssertEqual(tiles.element(boundBy: 0).label, "一键开燃")
        XCTAssertEqual(tiles.element(boundBy: 3).label, "破风玩家")
        XCTAssertEqual(tiles.element(boundBy: 4).label, "心跳打碟机")
        for (title, state, condition, shot) in [
            ("一键开燃", "已获得", "首次单次训练满 5 分钟", "badge"),
            ("心跳打碟机", "未获得", "累计完成 300 次开合跳", "badge-locked"),
            ("六边形战马", "未获得", "累计至少 30 个有效训练日\n且完成至少 5 种不同的训练动作", "badge-dual")
        ] {
            let tile = app.buttons[title]
            for _ in 0..<10 {
                if tile.exists && tile.isHittable { break }
                app.swipeUp()
            }
            XCTAssertTrue(tile.isHittable)
            XCTAssertEqual(tile.value as? String, state)
            XCTAssertGreaterThanOrEqual(tile.frame.height, 44)
            tile.tap()
            let close = app.buttons["closeBadge"]
            XCTAssertTrue(close.waitForExistence(timeout: 4))
            XCTAssertTrue(app.staticTexts[title].exists)
            XCTAssertTrue(app.staticTexts["解锁条件"].exists)
            XCTAssertTrue(app.staticTexts[condition].exists)
            XCTAssertTrue(app.staticTexts[state].exists)
            capture(app, shot)
            if title == "心跳打碟机" {
                XCTAssertTrue(app.staticTexts["已完成 180 次，目标 300 次"].exists)
            } else if title == "六边形战马" {
                XCTAssertTrue(app.staticTexts["已完成 16 天，目标 30 天"].exists)
                XCTAssertTrue(app.staticTexts["已完成 4 种动作，目标 5 种动作"].exists)
            }
            close.tap()
            XCTAssertTrue(close.waitForNonExistence(timeout: 4))
            XCTAssertTrue(tile.isHittable)
        }
        XCTAssertFalse(app.buttons["马力全开"].exists)
        app.navigationBars.buttons.firstMatch.tap()
        let settings = app.buttons["profileSettings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 4))
        settings.tap()
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 4))
    }

    @MainActor func testProfileSpace() {
        let app = launch()
        XCTAssertTrue(app.buttons["homeLogin"].waitForExistence(timeout: 10))
        app.buttons["homeLogin"].tap()
        XCTAssertTrue(app.buttons["switchAccountMode"].waitForExistence(timeout: 4))
        app.buttons["switchAccountMode"].tap()
        let email = app.textFields["loginEmail"]
        email.tap()
        email.typeText("profile@example.org")
        for key in ["loginPassword", "repeatPassword"] {
            let field = app.secureTextFields[key]
            field.tap()
            field.typeText(key == "repeatPassword" ? "Profile42\n" : "Profile42")
        }
        XCTAssertTrue(app.buttons["homeLogin"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.tabBars.buttons["我的"].waitForExistence(timeout: 10))
        app.tabBars.buttons["我的"].tap()
        let space = app.buttons["profileSpace"]
        let history = app.buttons["profileHistory"]
        XCTAssertTrue(space.waitForExistence(timeout: 5))
        XCTAssertLessThanOrEqual(space.frame.maxY, history.frame.minY + 1)
        func dismissChoices() {
            let cancel = app.buttons["取消"].firstMatch
            if cancel.exists { cancel.tap() }
            else { app.coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: 0.76)).tap() }
        }
        let avatar = app.buttons["profileIdentity"]
        XCTAssertEqual(avatar.label, "查看头像")
        XCTAssertLessThan(avatar.frame.maxX, app.buttons["profileNickname"].frame.minX)
        avatar.tap()
        XCTAssertTrue(app.buttons["拍照"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["从相册选择"].exists)
        XCTAssertTrue(app.buttons["saveAvatar"].isHittable)
        XCTAssertTrue(app.buttons["closeAvatar"].isHittable)
        XCTAssertFalse(app.alerts["编辑昵称"].exists)
        capture(app, "avatar")
        #if targetEnvironment(simulator)
        app.buttons["拍照"].firstMatch.tap()
        let unavailable = app.alerts["无法使用相机"]
        XCTAssertTrue(unavailable.waitForExistence(timeout: 4))
        unavailable.buttons["取消"].firstMatch.tap()
        #endif
        app.buttons["closeAvatar"].tap()
        app.buttons["profileNickname"].tap()
        XCTAssertTrue(app.alerts["编辑昵称"].waitForExistence(timeout: 4))
        app.alerts.buttons["取消"].tap()
        space.tap()
        let cover = app.buttons["spaceCover"]
        XCTAssertTrue(cover.waitForExistence(timeout: 4))
        let accountTab = app.tabBars.buttons["我的"]
        XCTAssertFalse(accountTab.exists && accountTab.isHittable)
        let signature = app.buttons["spaceSignature"]
        XCTAssertTrue(signature.isHittable)
        let middle = app.buttons["spaceBadge-9"]
        XCTAssertTrue(middle.waitForExistence(timeout: 4))
        XCTAssertEqual(middle.frame.midX, app.frame.midX, accuracy: 2)
        capture(app, "space")
        cover.tap()
        XCTAssertTrue(app.buttons["从相册选择"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["拍照"].exists)
        dismissChoices()
        app.buttons["spaceAvatar"].tap()
        XCTAssertTrue(app.buttons["拍照"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["saveAvatar"].exists)
        app.buttons["closeAvatar"].tap()

        let original = signature.value as? String
        signature.tap()
        let field = app.descendants(matching: .any)["signatureText"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        field.tap()
        app.typeText("7")
        app.buttons["cancelSignature"].tap()
        XCTAssertTrue(signature.waitForExistence(timeout: 4))
        XCTAssertEqual(signature.value as? String, original)
        signature.tap()
        field.tap()
        app.typeText("8")
        app.buttons["applySignature"].tap()
        XCTAssertTrue(signature.waitForExistence(timeout: 4))
        XCTAssertTrue((signature.value as? String)?.contains("8") == true)
        middle.tap()
        XCTAssertTrue(app.staticTexts["累计跑步 20 公里"].waitForExistence(timeout: 4))
        app.buttons["closeBadge"].tap()
        app.buttons["spaceBadgeDisplay"].tap()
        app.segmentedControls.buttons["自选"].tap()
        app.buttons["removeBadge-9"].tap()
        app.buttons["applyBadgeDisplay"].tap()
        XCTAssertTrue(cover.waitForExistence(timeout: 4))
        XCTAssertFalse(middle.exists)
        app.navigationBars.buttons.firstMatch.tap()
        let card = app.buttons["profileBadges"]
        XCTAssertTrue(card.waitForExistence(timeout: 4))
        XCTAssertTrue((card.value as? String)?.hasPrefix("核心锁定、三刷玩家") == true)
    }

    @MainActor func testProfileBadgeDisplay() {
        let app = launch()
        app.tabBars.buttons["我的"].tap()
        let card = app.buttons["profileBadges"]
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        let automatic = "破风玩家、核心锁定、三刷玩家"
        XCTAssertTrue((card.value as? String)?.hasPrefix(automatic) == true)
        card.tap()
        let edit = app.buttons["editBadgeDisplay"]
        XCTAssertTrue(edit.waitForExistence(timeout: 4))
        edit.tap()
        let preview = app.descendants(matching: .any)["badgeDisplayPreview"].firstMatch
        let apply = app.buttons["applyBadgeDisplay"]
        let cancel = app.buttons["cancelBadgeDisplay"]
        XCTAssertTrue(preview.waitForExistence(timeout: 4))
        XCTAssertEqual(preview.value as? String, automatic)
        capture(app, "badge-auto")
        app.segmentedControls.buttons["自选"].tap()
        let add = app.buttons["addBadge-1"]
        XCTAssertTrue(add.waitForExistence(timeout: 3))
        XCTAssertFalse(add.isEnabled)
        XCTAssertFalse(app.buttons["addBadge-3"].exists)
        capture(app, "badge-display")
        app.buttons["removeBadge-9"].tap()
        XCTAssertTrue(add.wait(for: \.isEnabled, toEqual: true, timeout: 3))
        add.tap()
        let custom = "核心锁定、三刷玩家、一键开燃"
        XCTAssertTrue(app.buttons["removeBadge-1"].waitForExistence(timeout: 3))
        XCTAssertEqual(preview.value as? String, custom)
        apply.tap()
        XCTAssertTrue(apply.waitForNonExistence(timeout: 4))
        app.navigationBars["徽章库"].buttons.firstMatch.tap()
        XCTAssertTrue(card.waitForExistence(timeout: 4))
        XCTAssertTrue((card.value as? String)?.hasPrefix(custom) == true)
        card.tap()
        edit.tap()
        app.segmentedControls.buttons["自动"].tap()
        XCTAssertEqual(preview.value as? String, automatic)
        cancel.tap()
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 4))
        edit.tap()
        XCTAssertTrue(preview.waitForExistence(timeout: 4))
        XCTAssertEqual(preview.value as? String, custom)
        app.segmentedControls.buttons["自动"].tap()
        apply.tap()
        XCTAssertTrue(apply.waitForNonExistence(timeout: 4))
        app.navigationBars["徽章库"].buttons.firstMatch.tap()
        XCTAssertTrue(card.waitForExistence(timeout: 4))
        XCTAssertTrue((card.value as? String)?.hasPrefix(automatic) == true)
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
        app.buttons["myPosts"].tap()
        XCTAssertTrue(app.staticTexts["还没有发布过帖子"].waitForExistence(timeout: 4))
        XCTAssertFalse(card.exists)
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["newPost"].tap()
        XCTAssertTrue(app.buttons["返回"].waitForExistence(timeout: 3))
        app.buttons["返回"].tap()
        app.tabBars.buttons["我的"].tap()
        app.buttons["profileHistory"].tap()
        XCTAssertTrue(app.staticTexts["暂无本机记录"].waitForExistence(timeout: 5))
    }
}
