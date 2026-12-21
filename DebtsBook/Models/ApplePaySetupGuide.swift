import Foundation

/// The in-app setup steps for the Shortcuts automation, per iOS version. Keep in step with the
/// web guide (docs/apple-pay/index.html), which has the full detail.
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

    /// This device's iOS version, or the UI test override.
    static func currentIOSMajor(defaults: UserDefaults = .standard) -> Int {
        if TestModelContainer.isUITesting, defaults.integer(forKey: versionOverrideKey) > 0 {
            return defaults.integer(forKey: versionOverrideKey)
        }
        return ProcessInfo.processInfo.operatingSystemVersion.majorVersion
    }
}
