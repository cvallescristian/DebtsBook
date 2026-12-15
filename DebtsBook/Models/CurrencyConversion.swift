import Foundation

/// Paying in another currency. `Expense.amount` is always in the home currency, so budgets, splits and
/// balances never convert anything; the foreign amount, rate and fee are kept for display.
enum CurrencyConversion {
    /// home = foreign × rate × (1 + fee%), rounded to cents.
    static func homeAmount(_ foreign: Decimal, rate: Decimal, feePercent: Decimal) -> Decimal {
        (foreign * rate * (1 + feePercent / 100)).roundedToCents
    }

    /// The part of `homeAmount` that is the fee.
    static func feeAmount(_ foreign: Decimal, rate: Decimal, feePercent: Decimal) -> Decimal {
        homeAmount(foreign, rate: rate, feePercent: feePercent) - (foreign * rate).roundedToCents
    }

    /// Rates keep 6 decimals, enough for any pair.
    static func roundedRate(_ rate: Decimal) -> Decimal {
        var value = rate
        var result = Decimal()
        NSDecimalRound(&result, &value, 6, .plain)
        return result
    }

    static func rateText(_ rate: Decimal) -> String {
        rate.formatted(.number.precision(.fractionLength(0...6)).grouping(.never))
    }

    /// Currencies with a live rate (Frankfurter, from the European Central Bank).
    static let liveCodes: Set<String> = [
        "AUD", "BRL", "CAD", "CHF", "CNY", "CZK", "DKK", "EUR", "GBP", "HKD", "HUF", "IDR", "ILS", "INR", "ISK",
        "JPY", "KRW", "MXN", "MYR", "NOK", "NZD", "PHP", "PLN", "RON", "SEK", "SGD", "THB", "TRY", "USD", "ZAR",
    ]

    /// Every currency you can pay in, by name. The ones without a live rate take a typed rate.
    static var allCodes: [String] {
        Set(liveCodes).union(AppCurrency.codes).sorted {
            AppCurrency.name(for: $0).localizedCaseInsensitiveCompare(AppCurrency.name(for: $1)) == .orderedAscending
        }
    }

    static func hasLiveRate(from: String, to: String) -> Bool {
        liveCodes.contains(from) && liveCodes.contains(to)
    }
}

/// The currency a budget is usually paid in, and its card or cash fee.
struct BudgetCurrency: Equatable {
    let code: String
    let feePercent: Decimal?

    init?(code: String?, feePercent: Decimal?) {
        guard let code, code != AppCurrency.code else { return nil }
        self.code = code
        self.feePercent = feePercent
    }
}

extension ExpenseGroup {
    var spendCurrency: BudgetCurrency? { BudgetCurrency(code: currencyCode, feePercent: feePercent) }
}

extension SharedBudget {
    var spendCurrency: BudgetCurrency? { BudgetCurrency(code: currencyCode, feePercent: feePercent) }
}

extension Expense {
    /// Paid in another currency, with everything needed to show how it was converted. A build without
    /// currencies can change the amount and leave the old conversion behind; that one no longer counts.
    var isForeign: Bool {
        guard let foreignAmount, foreignCurrency != nil, let exchangeRate else { return false }
        let converted = CurrencyConversion.homeAmount(foreignAmount, rate: exchangeRate, feePercent: feePercent ?? 0)
        return abs(converted - amount) <= Decimal(string: "0.01")!
    }

    /// "A$200.00", or nil for an expense paid in the home currency.
    var foreignAmountText: String? {
        guard isForeign, let foreignAmount, let foreignCurrency else { return nil }
        return foreignAmount.formatted(.currency(code: foreignCurrency))
    }
}
