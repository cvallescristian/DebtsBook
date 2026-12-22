import Foundation

/// The in-app setup steps for the Shortcuts automation, per iOS version. Keep in step with the
/// web guide (docs/apple-pay/index.html), which has the full detail, and with the animation's scenes
/// (ApplePaySetupDemo), one per step.
enum ApplePaySetupGuide {
    /// What people paste into Shortcuts' "Describe a shortcut" box on iOS 27 and later.
    static let describeSentence = "When I pay with Apple Pay using any card, run the DebtsBook action \"Log Apple Pay Payment\" immediately."

    /// UI tests pick the version with `-applePayGuideVersion 27`; CI's simulator runs an older iOS.
    static let versionOverrideKey = "applePayGuideVersion"

    /// From iOS 27, Shortcuts builds an automation from a typed description.
    static func usesDescribeBox(iOSMajor: Int) -> Bool {
        iOSMajor >= 27
    }

    static func steps(iOSMajor: Int) -> [String] {
        if usesDescribeBox(iOSMajor: iOSMajor) {
            return [
                "Copy the sentence above.",
                "In Shortcuts, open Automation, tap + and paste it into Describe a shortcut.",
                "If it asks which shortcut to run, pick Log Apple Pay Payment.",
                "Tap Edit, then link Merchant, Amount and Card to the Transaction's Merchant, Amount and Card or Pass.",
                "Turn the automation on, with Notify off.",
            ]
        }
        return [
            "In Shortcuts, open Automation, tap + and choose Transaction.",
            "Select all your cards, keep every category, choose Run Immediately and tap Next.",
            "Tap New Blank Automation and add DebtsBook's Log Apple Pay Payment.",
            "Link Merchant, Amount and Card to Shortcut Input's Merchant, Amount and Card or Pass.",
            "Tap Done.",
        ]
    }

    /// What went wrong, in the words of the Apple Pay Import screen.
    static func explanation(for problem: ApplePayCaptureStatus.Problem) -> String {
        switch problem {
        case .amountMissing: "The automation ran, but DebtsBook didn't get an amount, so nothing was saved."
        case .amountUnreadable: "The automation ran, but the Amount it sent wasn't a number, so nothing was saved."
        case .merchantMissing: "Your last payment was saved as \"\(ApplePayCapture.unknownMerchant)\" because it came without a merchant name."
        }
    }

    static func fixSteps(for problem: ApplePayCaptureStatus.Problem, iOSMajor: Int) -> [String] {
        let field = problem == .merchantMissing ? "Merchant" : "Amount"
        let source = usesDescribeBox(iOSMajor: iOSMajor) ? "the Transaction" : "Shortcut Input"
        return [
            "In Shortcuts, open Automation and edit the one that runs Log Apple Pay Payment.",
            "Tap \(field) and link it to \(source)'s \(field).",
            "Pay with Apple Pay. This message goes away when a payment arrives complete.",
        ]
    }

    /// This device's iOS version, or the UI test override.
    static func currentIOSMajor(defaults: UserDefaults = .standard) -> Int {
        if TestModelContainer.isUITesting, defaults.integer(forKey: versionOverrideKey) > 0 {
            return defaults.integer(forKey: versionOverrideKey)
        }
        return ProcessInfo.processInfo.operatingSystemVersion.majorVersion
    }
}
