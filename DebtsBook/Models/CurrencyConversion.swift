import Foundation

/// Paying in another currency. `Expense.amount` is always in the home currency, so budgets, splits and
/// balances never convert anything; the foreign amount, rate and fee are kept for display.
enum CurrencyConversion {
    /// home = foreign × rate × (1 + fee%), rounded to the home currency's smallest unit (cents, or
    /// whole yen and pesos).
    static func homeAmount(_ foreign: Decimal, rate: Decimal, feePercent: Decimal, digits: Int = homeDigits) -> Decimal {
        round(foreign * rate * (1 + feePercent / 100), digits)
    }

    /// The part of `homeAmount` that is the fee.
    static func feeAmount(_ foreign: Decimal, rate: Decimal, feePercent: Decimal, digits: Int = homeDigits) -> Decimal {
        homeAmount(foreign, rate: rate, feePercent: feePercent, digits: digits) - round(foreign * rate, digits)
    }

    /// Decimals the home currency uses: 2 for NZD, 0 for JPY and CLP.
    static var homeDigits: Int { digits(for: AppCurrency.code) }

    static func digits(for code: String) -> Int {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = code
        return formatter.maximumFractionDigits
    }

    /// Rates keep 10 decimals, so even 1 IDR in EUR (about 0.000055) stays exact enough.
    static func roundedRate(_ rate: Decimal) -> Decimal {
        round(rate, 10)
    }

    static func rateText(_ rate: Decimal) -> String {
        rate.formatted(.number.precision(.significantDigits(1...6)).grouping(.never))
    }

    private static func round(_ value: Decimal, _ digits: Int) -> Decimal {
        var value = value
        var result = Decimal()
        NSDecimalRound(&result, &value, digits, .plain)
        return result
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
        // One smallest unit of slack (a cent, or a yen) for rounding.
        let unit = Decimal(sign: .plus, exponent: -CurrencyConversion.homeDigits, significand: 1)
        return abs(converted - amount) <= unit
    }

    /// "A$200.00", or nil for an expense paid in the home currency.
    var foreignAmountText: String? {
        guard isForeign, let foreignAmount, let foreignCurrency else { return nil }
        return foreignAmount.formatted(.currency(code: foreignCurrency))
    }
}
