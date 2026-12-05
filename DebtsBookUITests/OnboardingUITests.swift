import XCTest

final class OnboardingUITests: XCTestCase {

    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-requireFaceID", "NO", "-showOnboarding"]
        app.launch()
    }

    /// Offline: two steps, Friends explained as locked, a budget created, then the app opens.
    func testOfflineSetupCreatesABudget() {
        XCTAssertTrue(app.buttons["onboarding.start"].waitForExistence(timeout: 15))
        app.buttons["onboarding.start"].tap()

        XCTAssertTrue(app.buttons["onboarding.offline"].waitForExistence(timeout: 15))
        app.buttons["onboarding.offline"].tap()
        XCTAssertTrue(app.staticTexts["Friends stays locked"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Step 1 of 2"].exists)
        app.buttons["onboarding.next"].tap()

        XCTAssertTrue(app.staticTexts["Set up budgets"].waitForExistence(timeout: 15))
        app.buttons["Health"].tap()
        XCTAssertTrue(app.buttons["onboarding.next"].label.contains("Create 1 Budget"))
        app.buttons["onboarding.next"].tap()

        XCTAssertTrue(app.staticTexts["You're all set"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Offline on this iPhone"].exists)
        app.buttons["onboarding.finish"].tap()

        app.buttons["tab.expenses"].tap()
        XCTAssertTrue(app.staticTexts["Health"].waitForExistence(timeout: 15))
    }
}
