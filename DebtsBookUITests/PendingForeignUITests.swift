import XCTest

/// Launches with -pendingForeign: besides the pending "Countdown" payment, a payment of 12.50 EUR
/// at "Café de Flore". The home currency is the default (NZD).
final class PendingForeignUITests: XCTestCase {

    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-pendingForeign", "-requireFaceID", "NO"]
        app.launch()
    }

    /// Kept in the result bundle so CI can export it for review.
    private func screenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testForeignPaymentOpensInItsCurrency() {
        app.buttons["tab.expenses"].tap()
        let banner = app.buttons["reviewBanner"]
        XCTAssertTrue(banner.waitForExistence(timeout: 15))
        banner.tap()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Café de Flore")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15))
        XCTAssertTrue(row.label.contains("€12.50"), "Row was \(row.label)")
        screenshot("1 Foreign payment in Pending")

        row.tap()

        XCTAssertTrue(app.navigationBars["New Expense"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.textFields["Amount in EUR"].waitForExistence(timeout: 15))
        let amount = app.textFields["Amount in EUR"].value as? String ?? ""
        XCTAssertTrue(amount.contains("12.5"), "Amount was \(amount)")
        let currency = app.descendants(matching: .any)["expenseCurrency"]
        XCTAssertTrue(currency.label.contains("Euro"), "Currency was \(currency.label)")
        screenshot("2 New Expense in euros")
    }
}
