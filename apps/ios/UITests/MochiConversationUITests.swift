import XCTest

@MainActor final class MochiConversationUITests: XCTestCase {
    private func home(preview: Bool) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-test-journal", UUID().uuidString, "-test-signed-in",
                               "-AppleLanguages", "(zh-Hans)", "-mochi-room-hour", "10", "-test-mochi-voice"]
        if preview { app.launchArguments.append("-preview-content") }
        app.launch()
        XCTAssertTrue(app.buttons["mochi.write"].waitForExistence(timeout: 12))
        return app
    }

    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "mochi-" + name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func waitForFirstReply(_ preview: XCUIElement) {
        let reply = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@ AND label CONTAINS %@", "1 条未读", "墨驰"),
            object: preview
        )
        XCTAssertEqual(XCTWaiter.wait(for: [reply], timeout: 20), .completed)
        XCTAssertFalse(preview.label.contains("正在回复"))
    }

    func testReadComposeAndSchedule() {
        let app = home(preview: true)
        let preview = app.buttons["mochi.preview"]
        let room = app.descendants(matching: .any)["homeMochi"].firstMatch
        let before = room.frame
        let microphone = app.buttons["mochi.microphone"]
        XCTAssertTrue(microphone.isHittable)
        XCTAssertEqual(microphone.frame.midX, app.frame.midX, accuracy: 2)
        XCTAssertLessThanOrEqual(before.maxY, preview.frame.minY)
        XCTAssertTrue(preview.label.contains("健身房"))
        capture(app, "home")
        preview.tap()
        let close = app.buttons["mochi.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        capture(app, "read")
        close.tap()
        XCTAssertTrue(preview.wait(for: \.label, toEqual: "查看对话", timeout: 5))
        XCTAssertEqual(room.frame.maxY, before.maxY, accuracy: 1)
        app.buttons["mochi.write"].tap()
        let field = app.descendants(matching: .any)["mochi.input"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        app.typeText("20 min")
        app.buttons["mochi.send"].tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "20 min")).firstMatch.waitForExistence(timeout: 6))
        capture(app, "chat")
        app.buttons["mochi.more"].tap()
        app.buttons["每日留言"].firstMatch.tap()
        let toggle = app.switches["mochi.daily.enabled"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        let control = toggle.switches.firstMatch
        (control.exists ? control : toggle).tap()
        XCTAssertTrue(app.switches["mochi.daily.notify"].firstMatch.waitForExistence(timeout: 4))
        capture(app, "schedule")
        app.buttons["mochi.daily.save"].tap()
        XCTAssertTrue(close.waitForExistence(timeout: 4))
        close.tap()
        XCTAssertTrue(microphone.waitForExistence(timeout: 4))
        XCTAssertEqual(room.frame.maxY, before.maxY, accuracy: 1)
    }

    func testTapStopsAndSendsWithoutOverwritingDraft() {
        let app = home(preview: false)
        let preview = app.buttons["mochi.preview"]
        XCTAssertTrue(preview.label.contains("想聊"))
        let mic = app.buttons["mochi.microphone"]
        mic.tap()
        XCTAssertTrue(mic.wait(for: \.label, toEqual: "结束并发送", timeout: 3))
        mic.tap()
        XCTAssertTrue(preview.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        waitForFirstReply(preview)
        app.buttons["mochi.write"].tap()
        let transcript = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "只有一对哑铃"))
        XCTAssertTrue(transcript.firstMatch.waitForExistence(timeout: 6))
        XCTAssertEqual(transcript.count, 1)
        let field = app.descendants(matching: .any)["mochi.input"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        field.tap()
        app.typeText("run")
        let chatMic = app.buttons["mochi.chat.microphone"]
        XCTAssertTrue(chatMic.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        chatMic.tap()
        XCTAssertTrue(chatMic.wait(for: \.label, toEqual: "结束并发送", timeout: 3))
        chatMic.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertTrue(transcript.element(boundBy: 1).waitForExistence(timeout: 6))
        XCTAssertEqual(field.value as? String, "run")
        app.buttons["mochi.close"].tap()
        XCTAssertTrue(app.buttons["mochi.write"].waitForExistence(timeout: 5))
        app.buttons["mochi.write"].tap()
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        XCTAssertEqual(field.value as? String, "run")
    }

    func testSlideCancelsAndReleaseSends() {
        let app = home(preview: false)
        let mic = app.buttons["mochi.microphone"]
        let start = mic.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.38))
        let end = start.withOffset(CGVector(dx: 0, dy: -100))
        start.press(forDuration: 0.6, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.2)
        XCTAssertTrue(app.buttons["mochi.preview"].label.contains("想聊"))
        start.press(forDuration: 0.7)
        let preview = app.buttons["mochi.preview"]
        XCTAssertTrue(preview.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        waitForFirstReply(preview)
        preview.tap()
        let transcript = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "只有一对哑铃"))
        XCTAssertTrue(transcript.firstMatch.waitForExistence(timeout: 6))
        XCTAssertEqual(transcript.count, 1)
    }
}
