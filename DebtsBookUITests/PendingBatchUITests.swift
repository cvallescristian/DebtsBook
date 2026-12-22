import XCTest

/// Launches with -pendingBatch: pending Countdown, Starbucks (both logged before, in Groceries and
/// Coffee) and Corner Dairy (never logged).
final class PendingBatchUITests: XCTestCase {

    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-pendingBatch", "-requireFaceID", "NO"]
        app.launch()
    }

    /// Kept in the result bundle so CI can export it for review.
    private func screenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func header(_ text: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH[c] %@", text)).firstMatch
    }

    private func row(_ merchant: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", merchant)).firstMatch
    }

    func testLogAllFilesTheOnesWithHistory() {
        app.buttons["tab.expenses"].tap()
        let banner = app.buttons["reviewBanner"]
        XCTAssertTrue(banner.waitForExistence(timeout: 15))
        banner.tap()
        let logAll = app.buttons["logAllSuggested"]
        XCTAssertTrue(logAll.waitForExistence(timeout: 15))
        XCTAssertTrue(logAll.label.contains("Log 2 as usual"), "Button was \(logAll.label)")
        XCTAssertTrue(header("Pending · 3").exists)
        screenshot("1 Three payments, two with history")

        logAll.tap()

        XCTAssertTrue(header("Pending · 1").waitForExistence(timeout: 15))
        XCTAssertTrue(row("Corner Dairy").exists)
        XCTAssertFalse(row("Starbucks").exists)
        XCTAssertFalse(logAll.exists)
        screenshot("2 Only the new shop is left")
    }
}
