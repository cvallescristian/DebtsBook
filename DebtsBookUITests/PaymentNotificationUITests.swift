import XCTest

/// Launches with Countdown usually logged to Groceries (-pendingHistory) and a friend, Alex
/// (-pendingFriend). With -paymentNotifications, leaving the app captures a 54.20 Countdown payment
/// the way the Shortcuts action does, so the test decides when the notification appears.
final class PaymentNotificationUITests: XCTestCase {

    private var app: XCUIApplication!
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-paymentNotifications", "-pendingHistory", "-pendingFriend", "-friendsInUITests", "-requireFaceID", "NO"]
        app.launch()
    }

    /// Kept in the result bundle so CI can export it for review.
    private func screenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func wait(for element: XCUIElement, _ format: String) {
        expectation(for: NSPredicate(format: format), evaluatedWith: element)
        waitForExpectations(timeout: 15)
    }

    func testLogAPaymentFromItsNotification() {
        app.buttons["tab.settings"].tap()
        let link = app.buttons["notificationSettingsLink"]
        XCTAssertTrue(link.waitForExistence(timeout: 15))
        link.tap()
        let allow = app.switches["allowNotifications"]
        XCTAssertTrue(allow.waitForExistence(timeout: 15))
        allow.switches.firstMatch.tap()
        // Asked once per install, so it may already be allowed.
        let allowButton = springboard.buttons["Allow"]
        if allowButton.waitForExistence(timeout: 15) {
            allowButton.tap()
        }
        let eachPayment = app.switches["notifyEachPayment"]
        wait(for: eachPayment, "isEnabled == true")
        XCTAssertEqual(eachPayment.value as? String, "0", "Off by default")
        eachPayment.switches.firstMatch.tap()
        wait(for: eachPayment, "value == '1'")
        screenshot("1 New payments switch")

        XCUIDevice.shared.press(.home)
        let banner = springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "54.20")).firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: 15))
        wait(for: banner, "isHittable == true")
        screenshot("2 Payment notification")

        banner.press(forDuration: 1.5)
        let log = springboard.buttons["Log to Groceries"]
        XCTAssertTrue(log.waitForExistence(timeout: 15))
        XCTAssertTrue(springboard.buttons["Split with Alex"].exists)
        XCTAssertTrue(springboard.buttons["Later"].exists)
        screenshot("3 Quick actions")
        log.tap()

        app.activate()
        app.buttons["tab.expenses"].tap()
        let allExpenses = app.buttons["allExpensesLink"]
        XCTAssertTrue(allExpenses.waitForExistence(timeout: 15))
        allExpenses.tap()
        let logged = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "54.20")).firstMatch
        XCTAssertTrue(logged.waitForExistence(timeout: 15))
        screenshot("4 Logged without opening the app")
    }
}
