import Foundation
import SwiftData

/// A captured card payment that was really money back. Wallet doesn't tell refunds apart from
/// payments (Shortcuts only gets a merchant, amount, card and name), so the person says so and this
/// finds the expense it belongs to.
enum ExpenseRefund {
    /// How far back the original purchase can be.
    static let window: TimeInterval = 60 * 24 * 60 * 60

    /// The expense a refund from `merchant` belongs to: same merchant and currency, at least as big, and
    /// dated within the last 60 days. The exact amount wins, then the newest. Settled expenses and ones a
    /// friend paid are left alone.
    static func match(merchant: String, amount: Decimal, currencyCode: String?, date: Date, in expenses: [Expense]) -> Expense? {
        let key = ExpenseSuggestions.normalize(merchant)
        guard !key.isEmpty, amount > 0 else { return nil }
        // An expense typed in by hand can carry a later time the same day.
        let dates = date.addingTimeInterval(-window)...date.addingTimeInterval(24 * 60 * 60)
        let candidates = expenses.filter { expense in
            !expense.isSettled && expense.paidByMe && dates.contains(expense.date)
                && (ExpenseSuggestions.normalize(expense.title) == key
                    || ExpenseSuggestions.normalize(expense.sourceMerchant ?? "") == key)
                && paidCurrency(of: expense) == currencyCode
                && paidAmount(of: expense) >= amount
        }
        let newestFirst = candidates.sorted { $0.date > $1.date }
        return newestFirst.first { paidAmount(of: $0) == amount } ?? newestFirst.first
    }

    static func match(for pending: PendingExpense, in expenses: [Expense]) -> Expense? {
        match(merchant: pending.merchant, amount: pending.amount, currencyCode: pending.currencyCode, date: pending.date, in: expenses)
    }

    /// Whether the refund covers the whole expense, which then goes away.
    static func isFull(_ amount: Decimal, of expense: Expense) -> Bool {
        paidAmount(of: expense) <= amount
    }

    /// Takes part of an expense back. `amount` is in the currency it was paid in; a custom split shrinks
    /// in proportion, and a foreign expense keeps its rate and fee.
    static func reduce(_ expense: Expense, by amount: Decimal) {
        let before = expense.amount
        if expense.isForeign, let foreign = expense.foreignAmount, let rate = expense.exchangeRate {
            expense.foreignAmount = foreign - amount
            expense.amount = CurrencyConversion.homeAmount(foreign - amount, rate: rate, feePercent: expense.feePercent ?? 0)
        } else {
            expense.amount = before - amount
        }
        if expense.splitType == .custom, let owed = expense.customOwedAmount, before > 0 {
            expense.customOwedAmount = CurrencyConversion.round(owed * expense.amount / before, CurrencyConversion.homeDigits)
        }
    }

    /// What was paid at the till, in the currency it was paid in.
    static func paidAmount(of expense: Expense) -> Decimal {
        expense.isForeign ? expense.foreignAmount ?? expense.amount : expense.amount
    }

    private static func paidCurrency(of expense: Expense) -> String? {
        expense.isForeign ? expense.foreignCurrency : nil
    }
}
