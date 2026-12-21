import Testing
import Foundation
@testable import DebtsBook

struct ApplePaySetupGuideTests {

    @Test func iOS27UsesTheDescribeBox() {
        #expect(ApplePaySetupGuide.usesDescribeBox(iOSMajor: 27))
        #expect(ApplePaySetupGuide.usesDescribeBox(iOSMajor: 28))
        #expect(!ApplePaySetupGuide.usesDescribeBox(iOSMajor: 26))
    }

    @Test func iOS27StepsStartWithCopying() {
        let steps = ApplePaySetupGuide.steps(iOSMajor: 27)
        #expect(steps.first == "Copy the sentence above.")
        #expect(steps.contains { $0.contains("Describe a shortcut") })
    }

    @Test func iOS26StepsUseTheTransactionTrigger() {
        let steps = ApplePaySetupGuide.steps(iOSMajor: 26)
        #expect(steps.first?.contains("Transaction") == true)
        #expect(!steps.contains { $0.contains("Describe a shortcut") })
    }

    @Test func fixStepsNameTheFieldToLink() {
        #expect(ApplePaySetupGuide.fixSteps(for: .merchantMissing, iOSMajor: 26).contains { $0.contains("Shortcut Input's Merchant") })
        #expect(ApplePaySetupGuide.fixSteps(for: .amountMissing, iOSMajor: 27).contains { $0.contains("Transaction's Amount") })
        #expect(ApplePaySetupGuide.fixSteps(for: .amountUnreadable, iOSMajor: 26).contains { $0.contains("Shortcut Input's Amount") })
    }

    @Test func sentenceMatchesTheWebGuide() throws {
        // The web guide shows the same sentence; keep them identical so copying works either way.
        #expect(ApplePaySetupGuide.describeSentence.contains("\"Log Apple Pay Payment\""))
        #expect(ApplePaySetupGuide.describeSentence.hasPrefix("When I pay with Apple Pay using any card"))
    }
}
