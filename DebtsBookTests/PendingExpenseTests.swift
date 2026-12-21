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
