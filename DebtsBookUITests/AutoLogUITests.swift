import XCTest

/// Countdown logged 3 times in Groceries (-autoLogHistory), so To review offers to log it
/// automatically; -autoLogTrusted starts with Countdown already trusted.
final class AutoLogUITests: XCTestCase {

    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    private func launch(_ arguments: [String]) {
        app.launchArguments = ["-uiTesting", "-requireFaceID", "NO"] + arguments
        app.launch()
    }

    /// Kept in the result bundle so CI can export it for review.
    private func screenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func openReview() {
        app.buttons["tab.expenses"].tap()
        let banner = app.buttons["reviewBanner"]
        XCTAssertTrue(banner.waitForExistence(timeout: 15))
        banner.tap()
    }

    func testOfferThenLogAutomatically() {
        launch(["-autoLogHistory"])
        openReview()
        let always = app.buttons["autoLogAlways"]
        XCTAssertTrue(always.waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Always log Countdown to Groceries automatically?"].exists)
        screenshot("1 Offer to log Countdown automatically")

        always.tap()

        XCTAssertTrue(app.buttons["undoAutoLog"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["pendingExpenseRow"].exists)
        XCTAssertFalse(app.buttons["autoLogAlways"].exists)
        screenshot("2 Logged automatically, with Undo")
    }

    func testTrustedShopIsLoggedAndUndoPutsItBack() {
        launch(["-autoLogTrusted"])
        app.buttons["tab.expenses"].tap()
        let banner = app.buttons["reviewBanner"]
        XCTAssertTrue(banner.waitForExistence(timeout: 15))
        XCTAssertTrue(banner.label.contains("1 logged automatically"), "Banner was \(banner.label)")
        screenshot("3 Expenses tab after a payment was logged automatically")
        banner.tap()

        let undo = app.buttons["undoAutoLog"]
        XCTAssertTrue(undo.waitForExistence(timeout: 15))
        undo.tap()

        XCTAssertTrue(app.buttons["pendingExpenseRow"].firstMatch.waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["undoAutoLog"].exists)
        screenshot("4 Undo puts it back in Pending")
    }

    func testSettingsListsTrustedShops() {
        launch(["-autoLogTrusted"])
        app.buttons["tab.settings"].tap()
        XCTAssertTrue(app.buttons["securityLink"].waitForExistence(timeout: 15))
        // The setup card pushes the row below the fold, and List only loads rows near the screen:
        // scroll until it's there and can be tapped.
        let link = app.buttons["applePayImportLink"]
        for _ in 0..<6 where !(link.exists && link.isHittable) {
            app.swipeUp()
        }
        XCTAssertTrue(link.waitForExistence(timeout: 15))
        link.tap()

        let stop = app.buttons["stopAutoLog"]
        XCTAssertTrue(stop.waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Countdown"].exists)
        screenshot("5 Shops logged automatically in Settings")

        stop.tap()
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: stop)
        XCTAssertEqual(XCTWaiter.wait(for: [gone], timeout: 15), .completed)
    }
}
