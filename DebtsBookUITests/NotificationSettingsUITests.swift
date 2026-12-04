import XCTest

final class NotificationSettingsUITests: XCTestCase {

    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-requireFaceID", "NO", "-notifyFriendChanges", "NO"]
        app.launch()
    }

    /// UI tests run signed out: friends, and the pushes that come from them, need an account.
    func testSignedOutHidesFriendFeatures() {
        app.buttons["tab.friends"].tap()
        XCTAssertTrue(app.staticTexts["Split costs with friends"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["Sign In"].exists)

        app.buttons["tab.settings"].tap()
        XCTAssertTrue(app.buttons["Apple Pay Import"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["notificationSettingsLink"].exists)
    }
}
