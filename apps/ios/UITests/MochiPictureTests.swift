import XCTest

final class MochiPictureTests: XCTestCase {
    @MainActor func testMochiPreviewShowsBothObliquesWithoutChangingAvatar() {
        let app = XCUIApplication()
        app.launchArguments = ["-test-journal", UUID().uuidString, "-test-signed-in", "-AppleLanguages", "(zh-Hans)"]
        app.launch()
        let profile = app.tabBars.buttons["社交"]
        XCTAssertTrue(profile.waitForExistence(timeout: 15))
        app.openProfile()
        let slot = app.buttons["profileAvatarSlot"]
        XCTAssertTrue(slot.waitForExistence(timeout: 8))
        slot.tap()
        let preview = app.descendants(matching: .any)["mochiTurntable"].firstMatch
        XCTAssertTrue(preview.waitForExistence(timeout: 6))
        func capture(_ name: String, _ direction: String) {
            XCTAssertEqual(preview.value as? String, direction)
            let image = XCTAttachment(screenshot: app.screenshot())
            image.name = "Lymma-preview-" + name
            image.lifetime = .keepAlways
            add(image)
        }
        func turn(_ amount: CGFloat) {
            let start = preview.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.51))
            let end = preview.coordinate(withNormalizedOffset: CGVector(dx: 0.5 + amount, dy: 0.51))
            start.press(forDuration: 0.15, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.1)
        }
        capture("front", "正面")
        turn(-0.125)
        capture("left", "左前方")
        preview.tap()
        XCTAssertEqual(preview.value as? String, "正面")
        turn(0.125)
        capture("right", "右前方")
        app.buttons["previewCharacter-1"].tap()
        app.buttons["previewCharacter-0"].tap()
        XCTAssertEqual(preview.value as? String, "正面")
        app.buttons["closeCharacters"].tap()
        XCTAssertEqual(slot.value as? String, "墨驰")
    }
}
