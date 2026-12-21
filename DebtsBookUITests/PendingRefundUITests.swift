import XCTest

/// Launches with -pendingHistory: past Countdown expenses of 80 (last week) and 65, so the pending
/// 42.50 can be a refund of part of the newest one.
final class PendingRefundUITests: XCTestCase {

    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-pendingHistory", "-requireFaceID", "NO"]
        app.launch()
    }

    /// Kept in the result bundle so CI can export it for review.
    private func screenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testRefundComesOffTheOriginalExpense() {
        app.buttons["tab.expenses"].tap()
        let banner = app.buttons["reviewBanner"]
        XCTAssertTrue(banner.waitForExistence(timeout: 15))
        banner.tap()
        let pendingRow = app.buttons["pendingExpenseRow"].firstMatch
        XCTAssertTrue(pendingRow.waitForExistence(timeout: 15))

        pendingRow.tap()
        let refund = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "It was a refund")).firstMatch
        XCTAssertTrue(refund.waitForExistence(timeout: 15))
        screenshot("1 It was a refund in the menu")
        refund.tap()

        let confirm = app.buttons["Take It Off"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "37.50")).firstMatch.exists)
        screenshot("2 Confirm the refund")
        confirm.tap()

        XCTAssertTrue(app.staticTexts["All done"].waitForExistence(timeout: 15))
        app.buttons["Done"].tap()
        let allExpenses = app.buttons["allExpensesLink"]
        XCTAssertTrue(allExpenses.waitForExistence(timeout: 15))
        allExpenses.tap()
        let reduced = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "37.50"))
        XCTAssertTrue(reduced.firstMatch.waitForExistence(timeout: 15))
        screenshot("3 Countdown is now 37.50")
    }
}
