import XCTest

/// 冷启动后开始页的主按钮可见。小马启动动画约 3.3 秒，轻点可跳过，这里留足等待时间。
final class LaunchTests: XCTestCase {
    @MainActor func testStartPageShowsStrengthButton() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.buttons["力量训练"].waitForExistence(timeout: 15))
    }
}
