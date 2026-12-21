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
        // Payment reminders work without an account; the friend switches don't show.
        let notifications = app.buttons["notificationSettingsLink"]
        XCTAssertTrue(notifications.waitForExistence(timeout: 15))
        notifications.tap()
        XCTAssertTrue(app.switches["notifyPendingReview"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.switches.matching(NSPredicate(format: "label CONTAINS %@", "Friend requests")).firstMatch.exists)
        app.navigationBars["Notifications"].buttons.firstMatch.tap()

        XCTAssertTrue(app.buttons["setupGuideLink"].waitForExistence(timeout: 15))
        // Getting Started sits above Money, so scroll the rest of Settings into view.
        let applePayImport = app.buttons["applePayImportLink"]
        for _ in 0..<4 where !applePayImport.exists {
            app.swipeUp()
        }
        XCTAssertTrue(applePayImport.waitForExistence(timeout: 15))
    }
}
