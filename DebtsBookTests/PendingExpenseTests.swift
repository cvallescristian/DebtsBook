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

/// Runs of the Shortcuts action, including half-linked automations.
@MainActor
struct ApplePayCaptureTests {

    private let now = Date()

    private func makeContext() throws -> ModelContext {
        let context = TestModelContainer.shared.mainContext
        for pending in try context.fetch(FetchDescriptor<PendingExpense>()) {
            context.delete(pending)
        }
        return context
    }

    private func makeDefaults() -> UserDefaults {
        UserDefaults(suiteName: "ApplePayCaptureTests.\(UUID().uuidString)")!
    }

    @Test func completeRunIsSavedWithoutAProblem() throws {
        let context = try makeContext()
        let store = makeDefaults()
        #expect(ApplePayCapture.log(merchant: " Countdown ", amount: "$12.50", card: "Visa", at: now, defaults: store, to: context))
        let saved = try context.fetch(FetchDescriptor<PendingExpense>())
        #expect(saved.first?.merchant == "Countdown")
        #expect(saved.first?.amount == Decimal(string: "12.50"))
        #expect(ApplePayCaptureStatus.load(from: store) == ApplePayCaptureStatus(lastDate: now, lastMerchant: "Countdown"))
    }

    @Test(arguments: [nil, "", " "] as [String?])
    func missingMerchantStillSavesThePayment(merchant: String?) throws {
        let context = try makeContext()
        let store = makeDefaults()
        #expect(ApplePayCapture.log(merchant: merchant, amount: "$12.50", card: nil, at: now, defaults: store, to: context))
        #expect(try context.fetch(FetchDescriptor<PendingExpense>()).first?.merchant == "Apple Pay")
        #expect(ApplePayCaptureStatus.load(from: store).problem == .merchantMissing)
    }

    @Test(arguments: [nil, "", "\n"] as [String?])
    func missingAmountIsFlaggedBeforeAnyPaymentArrived(amount: String?) throws {
        let context = try makeContext()
        let store = makeDefaults()
        #expect(!ApplePayCapture.log(merchant: "Countdown", amount: amount, card: nil, at: now, defaults: store, to: context))
        #expect(try context.fetchCount(FetchDescriptor<PendingExpense>()) == 0)
        #expect(ApplePayCaptureStatus.load(from: store).problem == .amountMissing)
    }

    @Test func extraEmptyRunIsIgnoredWhilePaymentsArrive() throws {
        let context = try makeContext()
        let store = makeDefaults()
        ApplePayCapture.log(merchant: "Countdown", amount: "$12.50", card: nil, at: now, defaults: store, to: context)
        ApplePayCapture.log(merchant: nil, amount: "", card: nil, at: now.addingTimeInterval(5), defaults: store, to: context)
        #expect(try context.fetchCount(FetchDescriptor<PendingExpense>()) == 1)
        #expect(ApplePayCaptureStatus.load(from: store).problem == nil)
    }

    @Test func amountWithoutDigitsIsFlagged() throws {
        let context = try makeContext()
        let store = makeDefaults()
        #expect(!ApplePayCapture.log(merchant: "Countdown", amount: "Countdown", card: nil, at: now, defaults: store, to: context))
        #expect(ApplePayCaptureStatus.load(from: store).problem == .amountUnreadable)
    }

    @Test func zeroAmountIsIgnored() throws {
        let context = try makeContext()
        let store = makeDefaults()
        #expect(!ApplePayCapture.log(merchant: "Bus", amount: "$0.00", card: nil, at: now, defaults: store, to: context))
        #expect(ApplePayCaptureStatus.load(from: store) == ApplePayCaptureStatus())
    }

    @Test func nextCompletePaymentClearsTheProblem() throws {
        let context = try makeContext()
        let store = makeDefaults()
        ApplePayCapture.log(merchant: nil, amount: "$12.50", card: nil, at: now, defaults: store, to: context)
        ApplePayCapture.log(merchant: "Countdown", amount: "$8.00", card: nil, at: now.addingTimeInterval(60), defaults: store, to: context)
        #expect(ApplePayCaptureStatus.load(from: store).problem == nil)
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

@MainActor
struct ExpenseRefundTests {

    private let now = Date()

    private func daysAgo(_ days: Double) -> Date {
        now.addingTimeInterval(-days * 24 * 60 * 60)
    }

    private func match(_ amount: Decimal, currency: String? = nil, in expenses: [Expense]) -> Expense? {
        ExpenseRefund.match(merchant: "Countdown", amount: amount, currencyCode: currency, date: now, in: expenses)
    }

    @Test func prefersTheExactAmountThenTheNewest() {
        let older = Expense(title: "countdown", amount: 20, date: daysAgo(10))
        let newer = Expense(title: "Countdown", amount: 50, date: daysAgo(2))
        #expect(match(20, in: [older, newer]) === older)
        #expect(match(15, in: [older, newer]) === newer)
    }

    @Test func matchesTheWalletMerchantOfARenamedExpense() {
        let shop = Expense(title: "Weekly shop", amount: 20, date: daysAgo(1))
        shop.sourceMerchant = "Countdown"
        #expect(match(20, in: [shop]) === shop)
    }

    @Test func ignoresExpensesItCantBelongTo() {
        let alex = Friend(name: "Alex")
        let settled = Expense(title: "Countdown", amount: 50, date: daysAgo(1))
        settled.isSettled = true
        let expenses = [
            Expense(title: "Countdown", amount: 10, date: daysAgo(1)),
            Expense(title: "Countdown", amount: 50, date: daysAgo(61)),
            Expense(title: "Starbucks", amount: 50, date: daysAgo(1)),
            Expense(title: "Countdown", amount: 50, friend: alex, paidByMe: false, date: daysAgo(1)),
            settled,
        ]
        #expect(match(20, in: expenses) == nil)
    }

    @Test func currencyHasToMatch() {
        let home = Expense(title: "Countdown", amount: 50, date: daysAgo(1))
        let foreign = Expense(title: "Countdown", amount: 100, date: daysAgo(3))
        foreign.foreignAmount = 50
        foreign.foreignCurrency = "EUR"
        foreign.exchangeRate = 2
        #expect(match(20, in: [home, foreign]) === home)
        #expect(match(20, currency: "EUR", in: [home, foreign]) === foreign)
    }

    @Test func partialRefundKeepsTheRateAndACustomSplitsProportion() {
        let foreign = Expense(title: "Café", amount: 100)
        foreign.foreignAmount = 50
        foreign.foreignCurrency = "EUR"
        foreign.exchangeRate = 2
        ExpenseRefund.reduce(foreign, by: 20)
        #expect(foreign.foreignAmount == 30)
        #expect(foreign.amount == 60)
        #expect(foreign.isForeign)

        let shared = Expense(title: "Dinner", amount: 80, friend: Friend(name: "Alex"), splitType: .custom)
        shared.customOwedAmount = 20
        ExpenseRefund.reduce(shared, by: 40)
        #expect(shared.amount == 40)
        #expect(shared.owedAmount == 10)
    }

    @Test(arguments: [(Decimal(30), Decimal(12)), (Decimal(42), Decimal(0))])
    func applyingARefundAdjustsTheExpenseAndClearsPending(refund: Decimal, left: Decimal) throws {
        let context = TestModelContainer.shared.mainContext
        let title = "Refund Shop \(UUID().uuidString)"
        let expense = Expense(title: title, amount: 42, date: daysAgo(1))
        let pending = PendingExpense(merchant: title, amount: refund, date: now)
        context.insert(expense)
        context.insert(pending)
        try context.save()

        applyRefund(RefundRequest(pending: pending, expense: expense), in: context)

        let expenses = try context.fetch(FetchDescriptor<Expense>()).filter { $0.title == title }
        #expect(expenses.map(\.amount) == (left > 0 ? [left] : []))
        #expect(try !context.fetch(FetchDescriptor<PendingExpense>()).contains { $0.merchant == title })
        let activities = try context.fetch(FetchDescriptor<Activity>()).filter { $0.expenseTitle == title }
        #expect(activities.map(\.type) == [left > 0 ? .updated : .deleted])
        for activity in activities {
            context.delete(activity)
        }
        for expense in expenses {
            context.delete(expense)
        }
        try context.save()
    }
}
