import SwiftUI
import SwiftData

/// The values being entered in New / Edit Expense, shared by both screens.
@Observable
final class ExpenseDraft {
    var title = ""
    /// Typed text, so the Add button reacts on every keystroke.
    var amountText = ""
    var date = Date()
    var isPersonal = true
    var friendID: PersistentIdentifier?
    var groupID: PersistentIdentifier?
    /// A label of the picked budget, if any.
    var labelID: PersistentIdentifier?
    var paidByMe = true
    var splitType: SplitType = .equally
    var comment = ""
    /// For a custom split: what the person who didn't pay owes, as typed.
    var customOwedText = ""
    /// A budget shared with the picked friend (SharedBudget.id), if any.
    var sharedBudgetID: UUID?
    /// The suggestion the fields were filled from, for the "Filled from your usual …" hint.
    var filledFrom: String?
    /// The currency `amountText` is in; nil is the home currency. A foreign amount is converted with
    /// `rateText` and `feeText`, and `amount` is always the converted one.
    var currencyCode: String?
    var rateText = ""
    var feeText = ""
    /// The day today's rate is from, for the hint under it. nil for a typed or saved rate.
    var rateDay: String?
    /// You typed the rate (or it came from a saved expense): today's rate doesn't replace it.
    var rateEdited = false
    /// The currency was picked by hand, or the amount came from somewhere already in the home
    /// currency (a suggestion, a payment, a saved expense): picking a budget no longer switches it.
    var currencyChosen = false

    init() {}

    /// A new expense from a pending card payment: its title, amount, currency and date, plus how
    /// you usually log that merchant. A foreign payment uses the last saved rate, if there is one.
    init(pending: PendingExpense, usual: ExpenseSuggestion? = nil) {
        title = pending.merchant
        amountText = Self.text(for: pending.amount)
        date = pending.date
        useCurrency(pending.currencyCode)
        currencyChosen = true
        if let code = currencyCode, let quote = ExchangeRateService.shared.cachedQuote(from: code, to: AppCurrency.code, on: date) {
            applyQuote(quote, for: code)
        }
        if let usual {
            applyPendingHistory(usual)
        }
    }

    init(expense: Expense) {
        title = expense.title
        amountText = Self.text(for: expense.amount)
        date = expense.date
        isPersonal = expense.isPersonal
        friendID = expense.friend?.persistentModelID
        groupID = expense.group?.persistentModelID
        labelID = expense.label?.persistentModelID
        paidByMe = expense.paidByMe
        splitType = expense.splitType
        customOwedText = expense.customOwedAmount.map(Self.text(for:)) ?? ""
        comment = expense.comment ?? ""
        sharedBudgetID = expense.sharedBudgetID
        currencyChosen = true
        if expense.isForeign, let foreign = expense.foreignAmount, let rate = expense.exchangeRate {
            amountText = Self.text(for: foreign)
            currencyCode = expense.foreignCurrency
            rateText = CurrencyConversion.rateText(rate)
            feeText = expense.feePercent.map(Self.text(for:)) ?? ""
            rateEdited = true
        }
    }

    var isForeign: Bool {
        currencyCode != nil
    }

    /// The number typed, in `currencyCode`.
    var typedAmount: Decimal? {
        guard let value = Self.parse(amountText), value > 0 else { return nil }
        return value
    }

    var rate: Decimal? {
        guard let value = Self.parse(rateText), value > 0 else { return nil }
        return value
    }

    /// 0 when empty; nil when it isn't a percentage.
    var feePercent: Decimal? {
        guard !feeText.trimmingCharacters(in: .whitespaces).isEmpty else { return 0 }
        guard let value = Self.parse(feeText), value >= 0, value < 100 else { return nil }
        return value
    }

    /// Switches the currency the amount is typed in, keeping the number. The rate is fetched again;
    /// the fee becomes `fee` (the budget's, when it's the budget's currency).
    func useCurrency(_ code: String?, fee: Decimal? = nil) {
        let next = code == AppCurrency.code ? nil : code
        guard next != currencyCode else { return }
        currencyCode = next
        rateText = ""
        rateDay = nil
        rateEdited = false
        feeText = fee.map(Self.text(for:)) ?? ""
    }

    /// Fills in today's rate unless you typed your own.
    func applyQuote(_ quote: ExchangeRateService.Quote, for code: String) {
        guard currencyCode == code, !rateEdited else { return }
        rateText = CurrencyConversion.rateText(quote.rate)
        rateDay = quote.day
    }

    /// Saves what was paid, the rate and the fee on `expense`, or clears them for the home currency.
    func applyCurrency(to expense: Expense) {
        if let currencyCode, let typedAmount, let rate {
            expense.foreignAmount = typedAmount
            expense.foreignCurrency = currencyCode
            expense.exchangeRate = rate
            expense.feePercent = (feePercent ?? 0) > 0 ? feePercent : nil
        } else {
            expense.foreignAmount = nil
            expense.foreignCurrency = nil
            expense.exchangeRate = nil
            expense.feePercent = nil
        }
    }

    /// The shared budget to save: only for a connected friend, and only one shared with them.
    func sharedBudgetToSave(for friend: Friend?) -> UUID? {
        guard !isPersonal, let friend, let sharedBudgetID else { return nil }
        return SharedBudgetService.shared.budgets(for: friend).contains { $0.id == sharedBudgetID } ? sharedBudgetID : nil
    }

    /// The amount in the home currency: what's saved, split and counted in budgets.
    var amount: Decimal? {
        guard let typedAmount else { return nil }
        guard isForeign else { return typedAmount }
        guard let rate, let feePercent else { return nil }
        return CurrencyConversion.homeAmount(typedAmount, rate: rate, feePercent: feePercent)
    }

    /// The custom amount owed, when the split is custom and it fits within the amount.
    var customOwed: Decimal? {
        guard splitType == .custom, let owed = Self.parse(customOwedText), owed >= 0 else { return nil }
        if let amount, owed > amount {
            return nil
        }
        return owed
    }

    static func parse(_ text: String) -> Decimal? {
        let cleaned = text.filter { $0.isNumber || $0 == "." || $0 == "," }.replacingOccurrences(of: ",", with: ".")
        return Decimal(string: cleaned)
    }

    var trimmedTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var trimmedComment: String? {
        let trimmed = comment.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    var isValid: Bool {
        guard !trimmedTitle.isEmpty, amount != nil else { return false }
        if isPersonal {
            return true
        }
        return friendID != nil && (splitType != .custom || customOwed != nil)
    }

    var sharedShare: Decimal {
        Expense.myShare(of: amount ?? 0, splitType: splitType, paidByMe: paidByMe, customOwed: customOwed)
    }

    /// What this expense would add to the budgets, or nil if it doesn't count there.
    var spendingAmount: Decimal? {
        guard let amount else { return nil }
        if isPersonal {
            return amount
        }
        guard groupID != nil, sharedShare > 0 else { return nil }
        return sharedShare
    }

    func apply(_ suggestion: ExpenseSuggestion) {
        title = suggestion.title
        // A suggestion's amount is in the home currency.
        useCurrency(nil)
        currencyChosen = true
        amountText = Self.text(for: suggestion.amount)
        applyChoices(from: suggestion)
    }

    /// Fills in how you usually log a card payment (budget, label, friend and split), keeping its
    /// own title, amount, currency and date.
    func applyHistory(_ suggestion: ExpenseSuggestion) {
        applyChoices(from: suggestion)
        filledFrom = title
    }

    /// For a pending payment: the name you gave this merchant last time ("Weekly shop" rather than
    /// "COUNTDOWN 1234 AUCKLAND"), plus your usual choices.
    func applyPendingHistory(_ suggestion: ExpenseSuggestion) {
        useUsualName(suggestion)
        applyHistory(suggestion)
    }

    func useUsualName(_ suggestion: ExpenseSuggestion) {
        if !suggestion.title.isEmpty {
            title = suggestion.title
        }
    }

    /// An equal split with a friend that I paid, keeping the budget and label given (the merchant's usual).
    func splitEqually(with friendID: PersistentIdentifier, budget: PersistentIdentifier?, label: PersistentIdentifier?) {
        isPersonal = false
        self.friendID = friendID
        paidByMe = true
        splitType = .equally
        groupID = budget
        labelID = budget == nil ? nil : label
    }

    private func applyChoices(from suggestion: ExpenseSuggestion) {
        groupID = suggestion.group?.persistentModelID
        labelID = suggestion.label?.persistentModelID
        if let friend = suggestion.friend, AuthService.shared.isSignedIn {
            isPersonal = false
            friendID = friend.persistentModelID
            paidByMe = suggestion.paidByMe
            // A custom amount belongs to that one expense, so suggestions fall back to an equal split.
            splitType = suggestion.splitType == .custom ? .equally : suggestion.splitType
        } else {
            isPersonal = true
        }
        filledFrom = suggestion.title
    }

    static func text(for amount: Decimal) -> String {
        amount.formatted(.number.precision(.fractionLength(0...2)).grouping(.never))
    }
}
