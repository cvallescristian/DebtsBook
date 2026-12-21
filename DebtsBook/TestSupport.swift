import Foundation
import SwiftData

/// Under the unit test host, the real app boots for real (that's how hosted XCTest/swift-testing
/// bundles link against app code) — but SwiftData traps if two separate ModelContainers for the
/// same @Model types are both alive in one process. So the app and the tests share this single
/// in-memory container instead of each creating their own.
enum TestModelContainer {
    static let isRunningTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    /// Set only by DebtsBookUITests: the app runs against a throwaway in-memory store with
    /// seeded data and never restores a Supabase session, so UI tests can't touch real data.
    static let isUITesting = ProcessInfo.processInfo.arguments.contains("-uiTesting")

    static let shared: ModelContainer = {
        try! ModelContainer(
            for: Schema(AppModelContainer.modelTypes),
            configurations: .init(isStoredInMemoryOnly: true)
        )
    }()

    static func makeUITestContainer() -> ModelContainer {
        let container = try! ModelContainer(
            for: Schema(AppModelContainer.modelTypes),
            configurations: .init(isStoredInMemoryOnly: true)
        )
        container.mainContext.insert(PendingExpense(merchant: "Countdown", amount: Decimal(string: "42.50")!, cardName: "Visa"))
        // Payments left unreviewed for days, and notifications off, for the review reminder.
        if ProcessInfo.processInfo.arguments.contains("-reviewReminders") {
            UserDefaults.standard.removeObject(forKey: NotificationService.enabledKey)
            UserDefaults.standard.removeObject(forKey: NotificationService.pendingReviewKey)
            let day: TimeInterval = 24 * 60 * 60
            container.mainContext.insert(PendingExpense(merchant: "Starbucks", amount: Decimal(string: "6.50")!, cardName: "Visa", date: Date().addingTimeInterval(-4 * day)))
            container.mainContext.insert(PendingExpense(merchant: "Corner Dairy", amount: 3, cardName: "Visa", date: Date().addingTimeInterval(-5 * day)))
        }
        // Notifications off, and New payments at its default, for the notification after a payment.
        if ProcessInfo.processInfo.arguments.contains("-paymentNotifications") {
            UserDefaults.standard.removeObject(forKey: NotificationService.enabledKey)
            UserDefaults.standard.removeObject(forKey: NotificationService.eachPaymentKey)
        }
        // Several payments at once: Countdown and Starbucks have history, Corner Dairy doesn't.
        if ProcessInfo.processInfo.arguments.contains("-pendingBatch") {
            let groceries = ExpenseGroup(name: "Groceries")
            let coffee = ExpenseGroup(name: "Coffee")
            container.mainContext.insert(groceries)
            container.mainContext.insert(coffee)
            let lastWeek = Date().addingTimeInterval(-7 * 24 * 60 * 60)
            container.mainContext.insert(Expense(title: "Countdown", amount: 80, group: groceries, date: lastWeek))
            container.mainContext.insert(Expense(title: "Starbucks", amount: 6, group: coffee, date: lastWeek))
            container.mainContext.insert(PendingExpense(merchant: "Starbucks", amount: Decimal(string: "6.50")!, cardName: "Visa", date: Date().addingTimeInterval(-60 * 60)))
            container.mainContext.insert(PendingExpense(merchant: "Corner Dairy", amount: 3, cardName: "Visa", date: Date().addingTimeInterval(-2 * 60 * 60)))
        }
        // A friend you've shared with, for the "Split with" choices (needs -friendsInUITests too).
        if ProcessInfo.processInfo.arguments.contains("-pendingFriend") {
            let alex = Friend(name: "Alex")
            container.mainContext.insert(alex)
            container.mainContext.insert(Expense(title: "Dinner", amount: 60, friend: alex, date: Date().addingTimeInterval(-3 * 24 * 60 * 60)))
        }
        if ProcessInfo.processInfo.arguments.contains("-pendingForeign") {
            container.mainContext.insert(PendingExpense(merchant: "Café de Flore", amount: Decimal(string: "12.50")!, cardName: "Visa", currencyCode: "EUR"))
        }
        // Apple Pay setup status: none by default; -applePayWorking (2 hours ago) or -applePayQuiet (20 days ago).
        // -applePayNoAmount and -applePayNoMerchant run the capture as a half-linked automation would.
        let arguments = ProcessInfo.processInfo.arguments
        ApplePayCaptureStatus.reset()
        if arguments.contains("-applePayWorking") {
            ApplePayCaptureStatus.recordCapture(merchant: "Countdown", at: Date().addingTimeInterval(-2 * 60 * 60))
        } else if arguments.contains("-applePayQuiet") {
            ApplePayCaptureStatus.recordCapture(merchant: "Countdown", at: Date().addingTimeInterval(-20 * 24 * 60 * 60))
        } else if arguments.contains("-applePayNoAmount") {
            ApplePayCapture.log(merchant: "Countdown", amount: nil, card: "Visa", to: container.mainContext)
        } else if arguments.contains("-applePayNoMerchant") {
            ApplePayCapture.log(merchant: nil, amount: "$18.40", card: "Visa", to: container.mainContext)
        }
        // History for the pending payment: Countdown logged twice in Groceries, so opening it pre-fills that budget.
        if ProcessInfo.processInfo.arguments.contains("-pendingHistory") {
            let groceries = ExpenseGroup(name: "Groceries")
            container.mainContext.insert(groceries)
            container.mainContext.insert(ExpenseGroup(name: "Fun"))
            let lastWeek = Date().addingTimeInterval(-7 * 24 * 60 * 60)
            container.mainContext.insert(Expense(title: "Countdown", amount: 80, group: groceries, date: lastWeek))
            container.mainContext.insert(Expense(title: "countdown", amount: 65, group: groceries, date: lastWeek.addingTimeInterval(-24 * 60 * 60)))
        }
        // Countdown once logged from Apple Pay and renamed "Weekly shop": the pending Countdown should match it.
        if ProcessInfo.processInfo.arguments.contains("-pendingRenamed") {
            let groceries = ExpenseGroup(name: "Groceries")
            container.mainContext.insert(groceries)
            let shop = Expense(title: "Weekly shop", amount: 80, group: groceries, date: Date().addingTimeInterval(-7 * 24 * 60 * 60))
            shop.sourceMerchant = "Countdown"
            container.mainContext.insert(shop)
        }
        // Auto-log: none by default. -autoLogHistory logs Countdown 3 times in Groceries (enough for the
        // offer); -autoLogTrusted also trusts Countdown, so the pending Countdown is logged on launch.
        AutoLogRules.reset()
        if arguments.contains("-autoLogHistory") || arguments.contains("-autoLogTrusted") {
            let groceries = ExpenseGroup(name: "Groceries")
            container.mainContext.insert(groceries)
            for daysAgo in [7.0, 14, 21] {
                container.mainContext.insert(Expense(title: "Countdown", amount: 80, group: groceries, date: Date().addingTimeInterval(-daysAgo * 24 * 60 * 60)))
            }
        }
        if arguments.contains("-autoLogTrusted") {
            AutoLogRules.trust("Countdown")
        }
        if ProcessInfo.processInfo.arguments.contains("-accountSwitch") {
            let friend = Friend(name: "Sam")
            container.mainContext.insert(friend)
            container.mainContext.insert(Expense(title: "Dinner", amount: 30, friend: friend))
        }
        try? container.mainContext.save()
        return container
    }
}
