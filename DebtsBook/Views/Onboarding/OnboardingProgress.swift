import Foundation

/// The welcome setup's saved state (device-only) and how far along it is.
enum OnboardingProgress {
    static let completedKey = "onboarding.completed"
    static let cardHiddenKey = "onboarding.cardHidden"

    /// First launch only: an install that already has data or an account counts as set up.
    static func shouldShowOnLaunch(completed: Bool, signedIn: Bool, hasLocalData: Bool) -> Bool {
        !completed && !signedIn && !hasLocalData
    }

    /// Steps done out of those that apply: profile and budgets, plus friends when signed in.
    static func count(completed: Bool, signedIn: Bool, hasBudgets: Bool, hasLinkedFriend: Bool) -> (done: Int, total: Int) {
        var done = 0
        if completed { done += 1 }
        if hasBudgets { done += 1 }
        guard signedIn else { return (done, 2) }
        if hasLinkedFriend { done += 1 }
        return (done, 3)
    }

    /// The Apple Pay line on the last screen. Only a captured payment proves the automation works.
    static func applePaySummary(status: ApplePayCaptureStatus, openedSetup: Bool, now: Date = Date()) -> String {
        if status.state(now: now) == .notSetUp {
            return openedSetup ? "Waiting for a payment" : "Skipped"
        }
        return status.settingsCaption(now: now)
    }

    /// The colour each new budget gets, in order: the first ones no budget uses yet, then cycling.
    static func colorNames(forNew count: Int, used: [String?], existingCount: Int) -> [String] {
        var taken = Set(used.compactMap { $0 })
        var result: [String] = []
        for index in 0..<count {
            let name = GroupStyle.colorNames.first { !taken.contains($0) }
                ?? GroupStyle.colorNames[(existingCount + index) % GroupStyle.colorNames.count]
            taken.insert(name)
            result.append(name)
        }
        return result
    }
}
