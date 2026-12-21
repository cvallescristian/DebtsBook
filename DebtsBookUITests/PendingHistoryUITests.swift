import XCTest

/// Launches with -pendingHistory: besides the pending "Countdown" payment, two past Countdown
/// expenses in the Groceries budget (and an unused Fun budget).
final class PendingHistoryUITests: XCTestCase {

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

    private func budgetChip(_ name: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
    }

    func testPendingPaymentStartsWithUsualBudget() {
        app.buttons["tab.expenses"].tap()
        let banner = app.buttons["reviewBanner"]
        XCTAssertTrue(banner.waitForExistence(timeout: 15))
        banner.tap()
        let pendingRow = app.buttons["pendingExpenseRow"].firstMatch
        XCTAssertTrue(pendingRow.waitForExistence(timeout: 15))
        screenshot("1 Pending payment")

        pendingRow.tap()
        // With history the row offers one-tap choices; the full form is one of them.
        let editDetails = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Edit details")).firstMatch
        XCTAssertTrue(editDetails.waitForExistence(timeout: 15))
        editDetails.tap()

        XCTAssertTrue(app.navigationBars["New Expense"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Filled from your usual Countdown. Change anything."].waitForExistence(timeout: 15))
        // The payment keeps its own title and amount, not the history's.
        XCTAssertEqual(app.textFields["expenseTitle"].value as? String, "Countdown")
        let amount = app.textFields["expenseAmount"].value as? String ?? ""
        XCTAssertTrue(amount.contains("42.5"), "Amount was \(amount)")
        XCTAssertTrue(budgetChip("Groceries").waitForExistence(timeout: 15))
        XCTAssertTrue(budgetChip("Groceries").isSelected)
        XCTAssertFalse(budgetChip("Fun").isSelected)
        screenshot("2 New Expense filled from history")
    }

    func testOneTapLogsToTheUsualBudget() {
        app.buttons["tab.expenses"].tap()
        let banner = app.buttons["reviewBanner"]
        XCTAssertTrue(banner.waitForExistence(timeout: 15))
        banner.tap()
        let pendingRow = app.buttons["pendingExpenseRow"].firstMatch
        XCTAssertTrue(pendingRow.waitForExistence(timeout: 15))

        pendingRow.tap()
        let logToGroceries = app.buttons["Log to Groceries"]
        XCTAssertTrue(logToGroceries.waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["Fun"].exists)
        screenshot("3 One-tap menu")

        logToGroceries.tap()

        XCTAssertTrue(app.staticTexts["All done"].waitForExistence(timeout: 15))
        screenshot("4 Logged in one tap")
    }
}
