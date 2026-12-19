import XCTest

@MainActor extension XCUIApplication {
    func openProfile() {
        let social = tabBars.buttons["社交"]
        XCTAssertTrue(social.waitForExistence(timeout: 12))
        if !social.isSelected { social.tap() }
        let avatar = buttons["socialProfile"]
        XCTAssertTrue(avatar.waitForExistence(timeout: 5))
        avatar.tap()
        XCTAssertTrue(buttons["profileSettings"].waitForExistence(timeout: 5))
    }

    func closeProfile() {
        navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(buttons["socialProfile"].waitForExistence(timeout: 5))
    }

    func openHealthTools(food: Bool = false) {
        let health = tabBars.buttons["健康"]
        XCTAssertTrue(health.waitForExistence(timeout: 12))
        if !health.isSelected { health.tap() }
        let detail = food ? "intakeGoal" : "sportMonth"
        if buttons[detail].exists { return }
        if !buttons["healthMonth"].exists && navigationBars.firstMatch.exists {
            navigationBars.buttons.firstMatch.tap()
        }
        let destination = buttons[food ? "healthNutrition" : "healthTraining"]
        XCTAssertTrue(destination.waitForExistence(timeout: 5))
        destination.tap()
        XCTAssertTrue(buttons[detail].waitForExistence(timeout: 5))
    }
}
