import XCTest

/// Launches the app with -uiTesting: an in-memory store seeded with one pending Apple Pay
/// payment ("Countdown", $42.50, Visa) and no Supabase session.
final class PendingExpenseUITests: XCTestCase {

    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-requireFaceID", "NO"]
        app.launch()
    }

    private func openExpenses() {
        app.buttons["tab.expenses"].tap()
    }

    /// Pending payments live behind the "to review" banner on the Expenses tab.
    private func openReview() {
        openExpenses()
        let banner = app.buttons["reviewBanner"]
        XCTAssertTrue(banner.waitForExistence(timeout: 15))
        banner.tap()
        XCTAssertTrue(pendingRow.waitForExistence(timeout: 15))
    }

    private var pendingRow: XCUIElement {
        app.buttons["pendingExpenseRow"].firstMatch
    }

    func testExpensesTabShowsPendingPayment() {
        openReview()
        XCTAssertTrue(pendingRow.waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Countdown"].exists)
        let header = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH[c] %@", "Pending · 1")).firstMatch
        XCTAssertTrue(header.exists)
    }

    func testTappingPendingPrefillsNewExpense() {
        openReview()
        pendingRow.tap()

        XCTAssertTrue(app.navigationBars["New Expense"].waitForExistence(timeout: 15))
        XCTAssertEqual(app.textFields["expenseTitle"].value as? String, "Countdown")
        let amount = app.textFields["expenseAmount"].value as? String ?? ""
        XCTAssertTrue(amount.contains("42.5"), "Amount was \(amount)")
        // UI tests run signed out, where expenses are only "Just me".
        XCTAssertFalse(app.buttons["With a friend"].exists)
        // No past Countdown expenses here, so nothing is filled from history.
        XCTAssertFalse(app.staticTexts["Filled from your usual Countdown. Change anything."].exists)
    }

    func testNewExpenseSignedOutIsJustMe() {
        openExpenses()
        app.buttons["tab.addExpense"].tap()

        XCTAssertTrue(app.navigationBars["New Expense"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["With a friend"].exists)
    }

    func testLoggingPendingCreatesExpenseAndClearsPending() {
        openReview()
        pendingRow.tap()
        XCTAssertTrue(app.navigationBars["New Expense"].waitForExistence(timeout: 15))

        app.buttons["addExpenseButton"].tap()

        XCTAssertTrue(app.staticTexts["All done"].waitForExistence(timeout: 15))
        XCTAssertFalse(pendingRow.exists)
        app.buttons["Done"].tap()
        let allExpenses = app.buttons["allExpensesLink"]
        XCTAssertTrue(allExpenses.waitForExistence(timeout: 15))
        allExpenses.tap()
        XCTAssertTrue(app.staticTexts["Countdown"].waitForExistence(timeout: 15))
    }

    func testDismissingPendingRemovesItWithoutAnExpense() {
        openReview()
        XCTAssertTrue(pendingRow.waitForExistence(timeout: 15))

        pendingRow.swipeLeft()
        app.buttons["Dismiss"].tap()

        XCTAssertFalse(pendingRow.waitForExistence(timeout: 2))
        XCTAssertFalse(app.staticTexts["Countdown"].exists)
        XCTAssertTrue(app.staticTexts["All done"].waitForExistence(timeout: 15))
    }

    func testProfileOpensApplePayImportGuide() {
        app.buttons["tab.settings"].tap()
        // The row can start under the floating tab bar; scroll it clear before tapping.
        app.swipeUp()
        app.buttons["applePayImportLink"].tap()

        XCTAssertTrue(app.navigationBars["Apple Pay Import"].waitForExistence(timeout: 15))
        // The setup animation comes first; the links are under the steps.
        let openShortcuts = app.buttons["Open Shortcuts"]
        for _ in 0..<4 where !(openShortcuts.exists && openShortcuts.isHittable) {
            app.swipeUp()
        }
        XCTAssertTrue(openShortcuts.exists)
        XCTAssertTrue(app.descendants(matching: .any)["Open Full Guide"].exists)
    }
}
