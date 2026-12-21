import XCTest

final class OnboardingUITests: XCTestCase {

    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-requireFaceID", "NO", "-showOnboarding"]
        app.launch()
    }

    /// Kept in the result bundle so CI can export it for review.
    private func screenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Offline: three steps, Friends explained as locked, a budget created, then the app opens.
    func testOfflineSetupCreatesABudget() {
        XCTAssertTrue(app.buttons["onboarding.start"].waitForExistence(timeout: 15))
        app.buttons["onboarding.start"].tap()

        XCTAssertTrue(app.buttons["onboarding.offline"].waitForExistence(timeout: 15))
        app.buttons["onboarding.offline"].tap()
        XCTAssertTrue(app.staticTexts["Friends stays locked"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Step 1 of 3"].exists)
        app.buttons["onboarding.next"].tap()

        XCTAssertTrue(app.staticTexts["Set up budgets"].waitForExistence(timeout: 15))
        app.buttons["Health"].tap()
        XCTAssertTrue(app.buttons["onboarding.next"].label.contains("Create 1 Budget"))
        app.buttons["onboarding.next"].tap()

        XCTAssertTrue(app.buttons["onboarding.applePayLater"].waitForExistence(timeout: 15))
        app.buttons["onboarding.applePayLater"].tap()

        XCTAssertTrue(app.staticTexts["You're all set"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Offline on this iPhone"].exists)
        app.buttons["onboarding.finish"].tap()

        app.buttons["tab.expenses"].tap()
        XCTAssertTrue(app.staticTexts["Health"].waitForExistence(timeout: 15))
    }

    /// Set Up opens the Apple Pay Import steps; closing them carries on with the setup.
    func testApplePaySetupOpensTheSteps() {
        XCTAssertTrue(app.buttons["onboarding.start"].waitForExistence(timeout: 15))
        screenshot("1 Welcome")
        app.buttons["onboarding.start"].tap()
        XCTAssertTrue(app.buttons["onboarding.offline"].waitForExistence(timeout: 15))
        app.buttons["onboarding.offline"].tap()
        app.buttons["onboarding.next"].tap()
        XCTAssertTrue(app.staticTexts["Set up budgets"].waitForExistence(timeout: 15))
        app.buttons["onboarding.next"].tap()

        XCTAssertTrue(app.staticTexts["Log Apple Pay payments automatically"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["onboarding.next"].label.contains("Set Up"))
        screenshot("2 Apple Pay step")
        app.buttons["onboarding.next"].tap()

        XCTAssertTrue(app.navigationBars["Apple Pay Import"].waitForExistence(timeout: 15))
        screenshot("3 Setup steps")
        app.buttons["onboarding.applePayDone"].tap()

        XCTAssertTrue(app.staticTexts["onboarding.applePayStatus"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["onboarding.applePayLater"].exists)
        XCTAssertTrue(app.buttons["onboarding.next"].label.contains("Finish Setup"))
        screenshot("4 After the steps")
        app.buttons["onboarding.next"].tap()

        XCTAssertTrue(app.staticTexts["You're all set"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Waiting for a payment"].exists)
        screenshot("5 All set")
    }
}
