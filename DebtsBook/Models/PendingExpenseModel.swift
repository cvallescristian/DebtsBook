import Foundation
import SwiftData

/// An Apple Pay payment captured by the Shortcuts "Transaction" automation, waiting to be
/// turned into a real Expense or dismissed. Local only: never synced or backed up.
@Model
class PendingExpense {
    var merchant: String = ""
    var amount: Decimal = 0
    var cardName: String?
    var date: Date = Date()
    /// The currency the payment was made in when it isn't the home one (ISO code, e.g. "EUR");
    /// nil is the home currency. `amount` is then in this currency, not converted.
    var currencyCode: String?
    /// Put back with Undo after it was logged automatically: wait for you instead of logging it again.
    var skipAutoLog: Bool = false

    init(merchant: String, amount: Decimal, cardName: String? = nil, date: Date = Date(), currencyCode: String? = nil) {
        self.merchant = merchant
        self.amount = amount
        self.cardName = cardName
        self.date = date
        self.currencyCode = currencyCode
    }

    /// The currency to show and log `amount` in.
    var displayCurrencyCode: String {
        currencyCode ?? AppCurrency.code
    }

    /// Symbols written before or after an amount, checked longest first so "CA$" wins over "A$".
    private static let symbolCodes: [(String, String)] = [
        ("NZ$", "NZD"), ("AU$", "AUD"), ("A$", "AUD"), ("US$", "USD"), ("CA$", "CAD"), ("C$", "CAD"),
        ("HK$", "HKD"), ("SG$", "SGD"), ("S$", "SGD"), ("MX$", "MXN"), ("R$", "BRL"),
        ("€", "EUR"), ("£", "GBP"), ("¥", "JPY"), ("₩", "KRW"), ("₹", "INR"), ("฿", "THB"), ("₱", "PHP"), ("₪", "ILS"),
    ].sorted { $0.0.count > $1.0.count }

    private static let isoCodes = Set(Locale.Currency.isoCurrencies.map(\.identifier))

    /// Currencies whose own symbol is a bare "$" where they're used.
    private static let dollarCodes: Set<String> = ["USD", "NZD", "AUD", "CAD", "HKD", "SGD", "MXN", "CLP"]

    /// The currency of an amount as Shortcuts formats it ("€12,50", "US$5.00", "12.50 GBP"), or nil
    /// when it's the home currency or can't be told. A bare "$" is the home currency when that is a
    /// dollar, otherwise US dollars.
    static func parseCurrency(_ text: String, home: String) -> String? {
        let code = detectedCurrency(text, home: home)
        return code == home ? nil : code
    }

    private static func detectedCurrency(_ text: String, home: String) -> String? {
        let upper = text.uppercased()
        let letters = upper.split { !$0.isLetter }.map(String.init)
        if let iso = letters.first(where: { $0.count == 3 && isoCodes.contains($0) }) {
            return iso
        }
        if let match = symbolCodes.first(where: { upper.contains($0.0) }) {
            return match.1
        }
        if upper.contains("$") {
            return dollarCodes.contains(home) ? home : "USD"
        }
        return nil
    }

    /// Shortcuts passes the amount as formatted text ("$12.50", "NZ$1,234.50", "12,50 €").
    /// The last "." or "," is the decimal separator when two or fewer digits follow it.
    static func parseAmount(_ text: String) -> Decimal? {
        let kept = text.filter { $0.isNumber || $0 == "." || $0 == "," }
        guard kept.contains(where: \.isNumber) else { return nil }

        var integerPart = kept
        var fractionPart = ""
        if let separator = kept.lastIndex(where: { $0 == "." || $0 == "," }) {
            let fraction = kept[kept.index(after: separator)...]
            if fraction.count <= 2 {
                integerPart = String(kept[..<separator])
                fractionPart = String(fraction)
            }
        }
        let digits = integerPart.filter(\.isNumber)
        let normalized = fractionPart.isEmpty ? digits : "\(digits.isEmpty ? "0" : digits).\(fractionPart)"
        return Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX"))
    }

    /// Inserts a pending expense unless the same payment was already logged within a minute
    /// (an automation can fire twice, e.g. phone and watch). Returns whether it was added.
    @discardableResult
    static func add(merchant: String, amount: Decimal, cardName: String?, date: Date = Date(), currencyCode: String? = nil, to context: ModelContext) -> Bool {
        let window = date.addingTimeInterval(-60)...date.addingTimeInterval(60)
        let existing = (try? context.fetch(FetchDescriptor<PendingExpense>())) ?? []
        let isDuplicate = existing.contains {
            $0.merchant == merchant && $0.amount == amount && window.contains($0.date)
        }
        guard !isDuplicate else { return false }
        context.insert(PendingExpense(merchant: merchant, amount: amount, cardName: cardName, date: date, currencyCode: currencyCode))
        try? context.save()
        return true
    }
}
