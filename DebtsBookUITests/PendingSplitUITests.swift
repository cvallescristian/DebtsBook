import XCTest

/// Launches with Countdown history in Groceries (-pendingHistory) and a friend, Alex, you've shared
/// a dinner with (-pendingFriend). -friendsInUITests shows the split choices, which need an account.
final class PendingSplitUITests: XCTestCase {

    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-pendingHistory", "-pendingFriend", "-friendsInUITests", "-requireFaceID", "NO"]
        app.launch()
    }

    /// Kept in the result bundle so CI can export it for review.
    private func screenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testSplitWithAFriendInOneTap() {
        app.buttons["tab.expenses"].tap()
        let banner = app.buttons["reviewBanner"]
        XCTAssertTrue(banner.waitForExistence(timeout: 15))
        banner.tap()
        let pendingRow = app.buttons["pendingExpenseRow"].firstMatch
        XCTAssertTrue(pendingRow.waitForExistence(timeout: 15))

        pendingRow.tap()
        let split = app.buttons["Split with Alex"]
        XCTAssertTrue(split.waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["Log to Groceries"].exists)
        screenshot("1 Split with a friend in the menu")

        split.tap()

        XCTAssertTrue(app.staticTexts["All done"].waitForExistence(timeout: 15))
        app.buttons["Done"].tap()
        let allExpenses = app.buttons["allExpensesLink"]
        XCTAssertTrue(allExpenses.waitForExistence(timeout: 15))
        allExpenses.tap()
        let logged = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Countdown")).firstMatch
        XCTAssertTrue(logged.waitForExistence(timeout: 15))
        screenshot("2 Logged as a split with Alex")
    }
}
