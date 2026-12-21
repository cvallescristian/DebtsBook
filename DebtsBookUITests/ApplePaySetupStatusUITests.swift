import XCTest

/// The Apple Pay Import status, seeded by launch argument: none (not set up), -applePayWorking
/// (last capture 2 hours ago) or -applePayQuiet (20 days ago).
final class ApplePaySetupStatusUITests: XCTestCase {

    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launch(_ extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-requireFaceID", "NO"] + extra
        app.launch()
    }

    /// Kept in the result bundle so CI can export it for review.
    private func screenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func openApplePayImport() {
        app.buttons["tab.settings"].tap()
        // The row can start under the floating tab bar; scroll it clear before tapping.
        app.swipeUp()
        let link = app.buttons["applePayImportLink"]
        XCTAssertTrue(link.waitForExistence(timeout: 15))
        link.tap()
        XCTAssertTrue(app.navigationBars["Apple Pay Import"].waitForExistence(timeout: 15))
    }

    private func text(containing value: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", value)).firstMatch
    }

    func testNotSetUpShowsSteps() {
        launch()
        openApplePayImport()
        XCTAssertTrue(text(containing: "Not set up yet").waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["Open Shortcuts"].exists)
        XCTAssertFalse(text(containing: "don't see it").exists)
        screenshot("1 Not set up")
    }

    func testWorkingShowsLastCaptureAndCollapsesSteps() {
        launch(["-applePayWorking"])
        openApplePayImport()
        XCTAssertTrue(text(containing: "Working").waitForExistence(timeout: 15))
        XCTAssertTrue(text(containing: "Last payment captured: Countdown").exists)
        XCTAssertFalse(app.buttons["Open Shortcuts"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["applePaySetupSteps"].exists)
        screenshot("2 Working")
    }

    func testQuietShowsTroubleshooting() {
        launch(["-applePayQuiet"])
        openApplePayImport()
        XCTAssertTrue(text(containing: "No payments lately").waitForExistence(timeout: 15))
        XCTAssertTrue(text(containing: "don't see it").exists)
        XCTAssertTrue(text(containing: "Low Power Mode").exists)
        screenshot("3 Quiet")
    }

    func testUnlinkedAmountShowsHowToFixIt() {
        launch(["-applePayNoAmount"])
        openApplePayImport()
        XCTAssertTrue(text(containing: "Needs a quick fix").waitForExistence(timeout: 15))
        XCTAssertTrue(text(containing: "didn't get an amount").exists)
        XCTAssertTrue(text(containing: "How to fix it").exists)
        screenshot("8 Amount not linked")
    }

    func testUnlinkedMerchantStillCapturesAndShowsHowToFixIt() {
        launch(["-applePayNoMerchant"])
        openApplePayImport()
        XCTAssertTrue(text(containing: "Needs a quick fix").waitForExistence(timeout: 15))
        XCTAssertTrue(text(containing: "without a merchant name").exists)
        screenshot("9 Merchant not linked")
    }

    func testFirstCaptureNoteShowsOnceUntilClosed() {
        launch(["-applePayWorking"])
        app.buttons["tab.expenses"].tap()
        let banner = app.buttons["reviewBanner"]
        XCTAssertTrue(banner.waitForExistence(timeout: 15))
        banner.tap()
        let note = app.staticTexts["Apple Pay Import works!"]
        XCTAssertTrue(note.waitForExistence(timeout: 15))
        screenshot("4 First capture note")

        app.buttons["firstCaptureNoteClose"].tap()
        XCTAssertFalse(note.waitForExistence(timeout: 2))
        XCTAssertTrue(app.buttons["pendingExpenseRow"].firstMatch.exists)
    }

    func testIOS26StepsUseTheTransactionTrigger() {
        launch(["-applePayGuideVersion", "26"])
        openApplePayImport()
        XCTAssertTrue(text(containing: "choose Transaction").waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["applePayCopySentence"].exists)
        screenshot("5 Setup steps on iOS 26")
    }

    func testIOS27OffersTheSentenceToCopy() {
        launch(["-applePayGuideVersion", "27"])
        openApplePayImport()
        XCTAssertTrue(app.descendants(matching: .any)["applePayDescribeSentence"].waitForExistence(timeout: 15))
        XCTAssertTrue(text(containing: "Describe a shortcut").exists)
        let copy = app.buttons["applePayCopySentence"]
        XCTAssertTrue(copy.exists)
        screenshot("6 Setup steps on iOS 27")

        copy.tap()
        XCTAssertTrue(app.buttons["Copied"].waitForExistence(timeout: 15))
        screenshot("7 Sentence copied")
    }
}
