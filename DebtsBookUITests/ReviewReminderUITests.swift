import XCTest

/// Launches with payments left in Pending for days (-reviewReminders). Leaving the app then delivers
/// the weekly reminder at once, so the test decides when it appears.
final class ReviewReminderUITests: XCTestCase {

    private var app: XCUIApplication!
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-reviewReminders", "-requireFaceID", "NO"]
        app.launch()
    }

    /// Kept in the result bundle so CI can export it for review.
    private func screenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testReminderOpensTheReview() {
        app.buttons["tab.settings"].tap()
        let link = app.buttons["notificationSettingsLink"]
        XCTAssertTrue(link.waitForExistence(timeout: 15))
        link.tap()

        let allow = app.switches["allowNotifications"]
        XCTAssertTrue(allow.waitForExistence(timeout: 15))
        XCTAssertFalse(app.switches["notifyPendingReview"].isEnabled)
        // The row is one element; the control itself is the inner switch.
        allow.switches.firstMatch.tap()
        // Asked once per install, so a retry may not see it.
        let allowButton = springboard.buttons["Allow"]
        if allowButton.waitForExistence(timeout: 15) {
            allowButton.tap()
        }
        let reminder = app.switches["notifyPendingReview"]
        expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: reminder)
        waitForExpectations(timeout: 15)
        screenshot("1 Payment reminder in Notifications")

        XCUIDevice.shared.press(.home)
        let banner = springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "3 payments to review")).firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: 15))
        // The banner exists before it has slid in, and screenshots don't wait for that.
        expectation(for: NSPredicate(format: "isHittable == true"), evaluatedWith: banner)
        waitForExpectations(timeout: 15)
        for shot in 1...3 where banner.exists {
            screenshot("2 Reminder, shot \(shot)")
        }

        banner.tap()
        XCTAssertTrue(app.buttons["pendingExpenseRow"].firstMatch.waitForExistence(timeout: 15))
        screenshot("3 Opens the payments to review")
    }
}
