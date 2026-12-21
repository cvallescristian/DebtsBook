import Testing
import Foundation
import SwiftData
@testable import DebtsBook

@MainActor
struct PendingExpenseTests {

    private func makeContext() throws -> ModelContext {
        let context = TestModelContainer.shared.mainContext
        for pending in try context.fetch(FetchDescriptor<PendingExpense>()) {
            context.delete(pending)
        }
        return context
    }

    @Test(arguments: [
        ("$12.50", Decimal(string: "12.50")),
        ("NZ$1,234.50", Decimal(string: "1234.50")),
        ("12,50 €", Decimal(string: "12.50")),
        ("1.234,5", Decimal(string: "1234.5")),
        ("$1,234", Decimal(string: "1234")),
        ("$5", Decimal(string: "5")),
        ("$.99", Decimal(string: "0.99")),
    ])
    func parsesFormattedAmounts(text: String, expected: Decimal?) {
        #expect(PendingExpense.parseAmount(text) == expected)
    }

    @Test(arguments: [
        ("€12,50", "NZD", "EUR"),
        ("12,50 €", "NZD", "EUR"),
        ("£8.00", "NZD", "GBP"),
        ("US$5.00", "NZD", "USD"),
        ("CA$5.00", "NZD", "CAD"),
        ("A$20", "NZD", "AUD"),
        ("12.50 GBP", "NZD", "GBP"),
        ("¥1,200", "NZD", "JPY"),
        ("$12.50", "EUR", "USD"),
    ] as [(String, String, String)])
    func detectsForeignCurrency(text: String, home: String, expected: String) {
        #expect(PendingExpense.parseCurrency(text, home: home) == expected)
    }

    @Test(arguments: [
        ("$12.50", "NZD"),
        ("NZ$12.50", "NZD"),
        ("€12,50", "EUR"),
        ("12.50", "NZD"),
        ("", "NZD"),
    ] as [(String, String)])
    func homeCurrencyIsNil(text: String, home: String) {
        #expect(PendingExpense.parseCurrency(text, home: home) == nil)
    }

    @Test func keepsTheCurrencyOnThePayment() throws {
        let context = try makeContext()
        PendingExpense.add(merchant: "Café", amount: 12.5, cardName: nil, currencyCode: "EUR", to: context)
        let saved = try context.fetch(FetchDescriptor<PendingExpense>())
        #expect(saved.first?.currencyCode == "EUR")
        #expect(saved.first?.displayCurrencyCode == "EUR")
    }

    @Test func rejectsTextWithoutDigits() {
        #expect(PendingExpense.parseAmount("") == nil)
        #expect(PendingExpense.parseAmount("free") == nil)
    }

    @Test func addsNewPayment() throws {
        let context = try makeContext()
        let added = PendingExpense.add(merchant: "Countdown", amount: 42, cardName: "Visa", to: context)
        #expect(added)
        #expect(try context.fetchCount(FetchDescriptor<PendingExpense>()) == 1)
    }

    @Test func skipsSamePaymentWithinAMinute() throws {
        let context = try makeContext()
        let date = Date()
        PendingExpense.add(merchant: "Countdown", amount: 42, cardName: "Visa", date: date, to: context)
        let added = PendingExpense.add(merchant: "Countdown", amount: 42, cardName: "Watch", date: date.addingTimeInterval(30), to: context)
        #expect(!added)
        #expect(try context.fetchCount(FetchDescriptor<PendingExpense>()) == 1)
    }

    @Test func keepsRepeatPurchaseLaterOn() throws {
        let context = try makeContext()
        let date = Date()
        PendingExpense.add(merchant: "Coffee", amount: 5, cardName: nil, date: date, to: context)
        let added = PendingExpense.add(merchant: "Coffee", amount: 5, cardName: nil, date: date.addingTimeInterval(600), to: context)
        #expect(added)
        #expect(try context.fetchCount(FetchDescriptor<PendingExpense>()) == 2)
    }
}

@MainActor
struct PendingQuickLogTests {

    private func makeContext() throws -> ModelContext {
        let context = TestModelContainer.shared.mainContext
        for pending in try context.fetch(FetchDescriptor<PendingExpense>()) {
            context.delete(pending)
        }
        return context
    }

    @Test func draftFromPendingUsesItsOwnAmountAndTheUsualBudget() {
        let food = ExpenseGroup(name: "Food")
        let pending = PendingExpense(merchant: "Countdown", amount: Decimal(string: "54.2")!, date: Date())
        let usual = ExpenseSuggestions.usual(for: "Countdown", in: [Expense(title: "Countdown", amount: 80, group: food)])
        let draft = ExpenseDraft(pending: pending, usual: usual)
        #expect(draft.title == "Countdown")
        #expect(draft.amount == Decimal(string: "54.2"))
        #expect(draft.groupID == food.persistentModelID)
        #expect(draft.isPersonal)
        #expect(draft.isValid)
    }

    @Test func draftFromARenamedMerchantUsesYourName() {
        let food = ExpenseGroup(name: "Food")
        let shop = Expense(title: "Weekly shop", amount: 80, group: food)
        shop.sourceMerchant = "COUNTDOWN 1234 AUCKLAND"
        let pending = PendingExpense(merchant: "COUNTDOWN 1234 AUCKLAND", amount: 42, date: Date())
        let draft = ExpenseDraft(pending: pending, usual: ExpenseSuggestions.usual(for: pending.merchant, in: [shop]))
        #expect(draft.title == "Weekly shop")
        #expect(draft.amount == 42)
        #expect(draft.groupID == food.persistentModelID)
    }

    @Test func foreignPaymentWithoutARateCantBeLoggedInOneTap() {
        let pending = PendingExpense(merchant: "Café", amount: 12.5, date: Date(timeIntervalSince1970: 0), currencyCode: "XAF")
        let draft = ExpenseDraft(pending: pending)
        #expect(draft.isForeign)
        #expect(draft.amount == nil)
        #expect(!draft.isValid)
    }

    @Test func splitWithAFriendIsAnEqualSplitIPaid() throws {
        let context = try makeContext()
        let alex = Friend(name: "Alex")
        let food = ExpenseGroup(name: "Food")
        context.insert(alex)
        context.insert(food)
        let pending = PendingExpense(merchant: "Dinner Place", amount: 60)
        context.insert(pending)
        try context.save()
        let draft = ExpenseDraft(pending: pending)
        draft.splitEqually(with: alex.persistentModelID, budget: food.persistentModelID, label: nil)
        #expect(draft.isValid)

        let expense = saveNewExpense(from: draft, friends: [alex], groups: [food], replacing: pending, in: context)

        #expect(expense?.friend?.name == "Alex")
        #expect(expense?.paidByMe == true)
        #expect(expense?.splitType == .equally)
        #expect(expense?.group?.name == "Food")
        #expect(expense?.owedAmount == 30)
        #expect(try context.fetchCount(FetchDescriptor<PendingExpense>()) == 0)
        for activity in try context.fetch(FetchDescriptor<Activity>()) where activity.expenseTitle == "Dinner Place" {
            context.delete(activity)
        }
        if let expense {
            context.delete(expense)
        }
        context.delete(alex)
        context.delete(food)
        try context.save()
    }

    @Test func savingFromAPendingPaymentRemovesIt() throws {
        let context = try makeContext()
        let pending = PendingExpense(merchant: "Corner Dairy", amount: 3)
        context.insert(pending)
        try context.save()
        let draft = ExpenseDraft(pending: pending)

        let expense = saveNewExpense(from: draft, friends: [], groups: [], replacing: pending, in: context)

        #expect(expense?.title == "Corner Dairy")
        #expect(expense?.amount == 3)
        #expect(expense?.sourceMerchant == "Corner Dairy")
        #expect(try context.fetchCount(FetchDescriptor<PendingExpense>()) == 0)
        for activity in try context.fetch(FetchDescriptor<Activity>()) where activity.expenseTitle == "Corner Dairy" {
            context.delete(activity)
        }
        if let expense {
            context.delete(expense)
        }
        try context.save()
    }
}

@MainActor
struct AutoLogTests {

    private func makeDefaults() -> UserDefaults {
        let defaults = UserDefaults(suiteName: "AutoLogTests")!
        AutoLogRules.reset(defaults)
        return defaults
    }

    private func history(_ count: Int, in group: ExpenseGroup?, friend: Friend? = nil) -> [Expense] {
        (0..<count).map { Expense(title: "AutoTest Mart", amount: 20, friend: friend, group: group, date: Date().addingTimeInterval(Double(-$0 - 1) * 86_400)) }
    }

    @Test func offersAfterThreeUsesInABudget() {
        let defaults = makeDefaults()
        let food = ExpenseGroup(name: "Food")
        let twice = ExpenseSuggestions.usual(for: "AutoTest Mart", in: history(2, in: food))
        let thrice = ExpenseSuggestions.usual(for: "AutoTest Mart", in: history(3, in: food))
        let noBudget = ExpenseSuggestions.usual(for: "AutoTest Mart", in: history(3, in: nil))
        let shared = ExpenseSuggestions.usual(for: "AutoTest Mart", in: history(3, in: food, friend: Friend(name: "Ana")))
        #expect(!AutoLogRules.shouldOffer(merchant: "AutoTest Mart", usual: twice, defaults: defaults))
        #expect(AutoLogRules.shouldOffer(merchant: "AutoTest Mart", usual: thrice, defaults: defaults))
        #expect(!AutoLogRules.shouldOffer(merchant: "AutoTest Mart", usual: noBudget, defaults: defaults))
        #expect(!AutoLogRules.shouldOffer(merchant: "AutoTest Mart", usual: shared, defaults: defaults))

        AutoLogRules.decline("autotest  mart", defaults: defaults)
        #expect(!AutoLogRules.shouldOffer(merchant: "AutoTest Mart", usual: thrice, defaults: defaults))
    }

    @Test func stoppingAShopRemovesItAndDoesntOfferAgain() {
        let defaults = makeDefaults()
        AutoLogRules.trust(" AutoTest Mart ", defaults: defaults)
        #expect(AutoLogRules.trusted(defaults) == ["autotest mart": "AutoTest Mart"])
        AutoLogRules.stopTrusting("AutoTest Mart", defaults: defaults)
        #expect(AutoLogRules.trusted(defaults).isEmpty)
        #expect(AutoLogRules.isDeclined("AutoTest Mart", defaults: defaults))
    }

    @Test func runLogsTrustedShopsAndUndoPutsItBack() throws {
        let defaults = makeDefaults()
        let context = TestModelContainer.shared.mainContext
        let food = ExpenseGroup(name: "AutoTest Food")
        context.insert(food)
        let past = history(3, in: food)
        past.forEach { context.insert($0) }
        let trusted = PendingExpense(merchant: "AutoTest Mart", amount: 12)
        let other = PendingExpense(merchant: "AutoTest Other", amount: 5)
        context.insert(trusted)
        context.insert(other)
        try context.save()

        #expect(AutoLog.run(in: context, defaults: defaults) == 0)
        AutoLogRules.trust("AutoTest Mart", defaults: defaults)
        #expect(AutoLog.run(in: context, defaults: defaults) == 1)

        let logged = try #require(try context.fetch(FetchDescriptor<Expense>()).first { $0.isAutoLogged && $0.title == "AutoTest Mart" })
        #expect(logged.amount == 12)
        #expect(logged.group?.name == "AutoTest Food")
        #expect(logged.sourceMerchant == "AutoTest Mart")
        #expect(AutoLog.recent([logged]).count == 1)
        #expect(AutoLog.recent([logged], now: Date().addingTimeInterval(4 * 86_400)).isEmpty)
        let pendingMerchants = try context.fetch(FetchDescriptor<PendingExpense>()).map(\.merchant)
        #expect(pendingMerchants.contains("AutoTest Other"))
        #expect(!pendingMerchants.contains("AutoTest Mart"))

        AutoLog.undo(logged, in: context)
        let back = try #require(try context.fetch(FetchDescriptor<PendingExpense>()).first { $0.merchant == "AutoTest Mart" })
        #expect(back.amount == 12)
        #expect(back.skipAutoLog)
        // Put back by Undo: it waits for you instead of being logged again.
        #expect(AutoLog.run(in: context, defaults: defaults) == 0)

        for pending in try context.fetch(FetchDescriptor<PendingExpense>()) where pending.merchant.hasPrefix("AutoTest") {
            context.delete(pending)
        }
        for activity in try context.fetch(FetchDescriptor<Activity>()) where activity.expenseTitle == "AutoTest Mart" {
            context.delete(activity)
        }
        for expense in try context.fetch(FetchDescriptor<Expense>()) where expense.title == "AutoTest Mart" {
            context.delete(expense)
        }
        context.delete(food)
        try context.save()
    }
}
