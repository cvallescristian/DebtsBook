import Testing
import Foundation
import SwiftData
@testable import DebtsBook

@MainActor
@Suite(.serialized)
struct PaymentNotificationTests {

    private let food = ExpenseGroup(name: "Food")
    private let alex = Friend(name: "Alex")

    /// An empty store with Countdown usually logged to Food, and a dinner shared with Alex.
    private func makeContext() throws -> ModelContext {
        let context = TestModelContainer.shared.mainContext
        AccountOwnership.eraseLocalData(in: context)
        context.insert(food)
        context.insert(alex)
        context.insert(Expense(title: "Countdown", amount: 80, group: food))
        context.insert(Expense(title: "Dinner", amount: 60, friend: alex))
        try context.save()
        return context
    }

    private func addPayment(_ merchant: String = "Countdown", to context: ModelContext) throws -> PendingExpense {
        let pending = PendingExpense(merchant: merchant, amount: Decimal(string: "54.20")!)
        context.insert(pending)
        try context.save()
        return pending
    }

    private func offer(for pending: PendingExpense, in context: ModelContext, sharesWithFriends: Bool = true) throws -> PaymentNotification.Offer? {
        PaymentNotification.offer(
            for: pending,
            expenses: try context.fetch(FetchDescriptor<Expense>()),
            friends: try context.fetch(FetchDescriptor<Friend>()),
            sharesWithFriends: sharesWithFriends
        )
    }

    private func logged(in context: ModelContext) throws -> Expense? {
        try context.fetch(FetchDescriptor<Expense>()).first { $0.amount == Decimal(string: "54.20")! }
    }

    @Test func offersTheUsualBudgetAndTheClosestFriend() throws {
        let context = try makeContext()
        let pending = try addPayment(to: context)
        #expect(try offer(for: pending, in: context) == PaymentNotification.Offer(logTitle: "Log to Food", splitTitle: "Split with Alex"))
        #expect(try offer(for: pending, in: context, sharesWithFriends: false) == PaymentNotification.Offer(logTitle: "Log to Food", splitTitle: nil))
    }

    @Test func noOfferForAShopWithoutHistory() throws {
        let context = try makeContext()
        let pending = try addPayment("Corner Dairy", to: context)
        #expect(try offer(for: pending, in: context) == nil)
    }

    @Test func noOfferForAShopLoggedAutomatically() throws {
        let context = try makeContext()
        let pending = try addPayment(to: context)
        let name = "PaymentNotificationTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let expenses = try context.fetch(FetchDescriptor<Expense>())
        func offer() -> PaymentNotification.Offer? {
            PaymentNotification.offer(for: pending, expenses: expenses, friends: [alex], sharesWithFriends: true, defaults: defaults)
        }
        #expect(offer() != nil)
        AutoLogRules.trust("Countdown", defaults: defaults)
        #expect(offer() == nil)
        // Put back with Undo: it waits for you again.
        pending.skipAutoLog = true
        #expect(offer() != nil)
    }

    @Test func logButtonLogsThePaymentToTheUsualBudget() throws {
        let context = try makeContext()
        let pending = try addPayment(to: context)
        let info = PaymentNotification.userInfo(for: pending, offer: try #require(try offer(for: pending, in: context)))

        #expect(PaymentNotification.perform(.log, userInfo: info, sharesWithFriends: true, in: context) == .logged)

        let expense = try #require(try logged(in: context))
        #expect(expense.group?.name == "Food")
        #expect(expense.isPersonal)
        #expect(try context.fetch(FetchDescriptor<PendingExpense>()).isEmpty)
    }

    @Test func splitButtonSplitsWithThatFriend() throws {
        let context = try makeContext()
        let pending = try addPayment(to: context)
        let info = PaymentNotification.userInfo(for: pending, offer: try #require(try offer(for: pending, in: context)))

        #expect(PaymentNotification.perform(.split, userInfo: info, sharesWithFriends: true, in: context) == .logged)

        let expense = try #require(try logged(in: context))
        #expect(expense.friend?.name == "Alex")
        #expect(expense.paidByMe)
        #expect(expense.splitType == .equally)
    }

    /// The account isn't confirmed when a button runs with the app closed: the upload must wait, not get lost.
    @Test func aSplitWithAConnectedFriendWaitsForUpload() throws {
        let context = try makeContext()
        alex.connectionID = UUID()
        alex.linkedUserID = UUID()
        let pending = try addPayment(to: context)
        let info = PaymentNotification.userInfo(for: pending, offer: try #require(try offer(for: pending, in: context)))

        #expect(PaymentNotification.perform(.split, userInfo: info, sharesWithFriends: true, in: context) == .logged)

        #expect(try #require(try logged(in: context)).needsSharedPush)
        AccountOwnership.eraseLocalData(in: context)
    }

    @Test func aPaymentAlreadyLoggedIsntLoggedTwice() throws {
        let context = try makeContext()
        let pending = try addPayment(to: context)
        let info = PaymentNotification.userInfo(for: pending, offer: try #require(try offer(for: pending, in: context)))
        #expect(PaymentNotification.perform(.log, userInfo: info, sharesWithFriends: true, in: context) == .logged)
        #expect(PaymentNotification.perform(.log, userInfo: info, sharesWithFriends: true, in: context) == .notPending)
        #expect(PaymentNotification.perform(.split, userInfo: info, sharesWithFriends: true, in: context) == .notPending)
        #expect(try context.fetch(FetchDescriptor<Expense>()).filter { $0.amount == Decimal(string: "54.20")! }.count == 1)
    }

    @Test func aButtonThatNoLongerMatchesLeavesThePaymentPending() throws {
        let context = try makeContext()
        let pending = try addPayment(to: context)
        let info = PaymentNotification.userInfo(for: pending, offer: try #require(try offer(for: pending, in: context)))
        food.name = "Groceries"
        #expect(PaymentNotification.perform(.log, userInfo: info, sharesWithFriends: true, in: context) == .needsReview)
        // Signed out since: friends are gone.
        #expect(PaymentNotification.perform(.split, userInfo: info, sharesWithFriends: false, in: context) == .needsReview)
        #expect(try context.fetch(FetchDescriptor<PendingExpense>()).count == 1)
    }

    @Test func offByDefaultAndNeedsBothSwitches() {
        let name = "PaymentNotificationTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(true, forKey: NotificationService.enabledKey)
        #expect(!PaymentNotification.isEnabled(in: defaults))
        defaults.set(true, forKey: NotificationService.eachPaymentKey)
        #expect(PaymentNotification.isEnabled(in: defaults))
        defaults.set(false, forKey: NotificationService.enabledKey)
        #expect(!PaymentNotification.isEnabled(in: defaults))
    }

    @Test func tappingItOpensTheReview() {
        #expect(NotificationRoute(userInfo: ["type": PaymentNotification.routeType]) == .pendingReview)
    }
}
