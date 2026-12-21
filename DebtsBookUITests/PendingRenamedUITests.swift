import XCTest

/// Launches with a past Countdown Apple Pay payment you renamed "Weekly shop" in Groceries
/// (-pendingRenamed). The new pending Countdown payment should still match it.
final class PendingRenamedUITests: XCTestCase {

    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-pendingRenamed", "-requireFaceID", "NO"]
        app.launch()
    }

    /// Kept in the result bundle so CI can export it for review.
    private func screenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func openPendingMenu() {
        app.buttons["tab.expenses"].tap()
        let banner = app.buttons["reviewBanner"]
        XCTAssertTrue(banner.waitForExistence(timeout: 15))
        banner.tap()
        let pendingRow = app.buttons["pendingExpenseRow"].firstMatch
        XCTAssertTrue(pendingRow.waitForExistence(timeout: 15))
        pendingRow.tap()
    }

    func testRenamedMerchantStillMatches() {
        openPendingMenu()
        let editDetails = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Edit details")).firstMatch
        XCTAssertTrue(editDetails.waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["Log to Groceries"].exists)
        screenshot("1 Countdown still matches your Groceries budget")
        editDetails.tap()

        XCTAssertTrue(app.navigationBars["New Expense"].waitForExistence(timeout: 15))
        XCTAssertEqual(app.textFields["expenseTitle"].value as? String, "Weekly shop")
        screenshot("2 New Expense uses your name for it")
    }

    func testOneTapLogsUnderYourName() {
        openPendingMenu()
        let usual = app.buttons["Log to Groceries"]
        XCTAssertTrue(usual.waitForExistence(timeout: 15))
        usual.tap()

        XCTAssertTrue(app.staticTexts["All done"].waitForExistence(timeout: 15))
        app.buttons["Done"].tap()
        let allExpenses = app.buttons["allExpensesLink"]
        XCTAssertTrue(allExpenses.waitForExistence(timeout: 15))
        allExpenses.tap()
        let shops = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Weekly shop"))
        XCTAssertTrue(shops.firstMatch.waitForExistence(timeout: 15))
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Countdown")).firstMatch.exists)
        screenshot("3 Logged as Weekly shop")
    }
}
