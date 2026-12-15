import Testing
import Foundation
@testable import DebtsBook

@MainActor
struct CurrencyConversionTests {
    /// A currency that isn't the home one, whatever the device is set to.
    private var foreign: String { AppCurrency.code == "AUD" ? "USD" : "AUD" }

    @Test func convertsWithRateAndFee() {
        #expect(CurrencyConversion.homeAmount(200, rate: Decimal(string: "1.092")!, feePercent: Decimal(string: "2.5")!) == Decimal(string: "223.86")!)
        #expect(CurrencyConversion.feeAmount(200, rate: Decimal(string: "1.092")!, feePercent: Decimal(string: "2.5")!) == Decimal(string: "5.46")!)
        #expect(CurrencyConversion.homeAmount(100, rate: Decimal(string: "1.2086")!, feePercent: 0) == Decimal(string: "120.86")!)
    }

    @Test func zeroDecimalHomeCurrencyRoundsToWholeUnits() {
        #expect(CurrencyConversion.digits(for: "JPY") == 0)
        #expect(CurrencyConversion.homeAmount(200, rate: Decimal(string: "96.43")!, feePercent: Decimal(string: "2.5")!, digits: 0) == 19768)
    }

    @Test func tinyRatesKeepTheirPrecision() {
        let rate = CurrencyConversion.roundedRate(Decimal(string: "0.0000553219")!)
        #expect(rate == Decimal(string: "0.0000553219")!)
        #expect(CurrencyConversion.rateText(rate) == "0.0000553219")
        #expect(CurrencyConversion.homeAmount(1_000_000, rate: rate, feePercent: 0, digits: 2) == Decimal(string: "55.32")!)
    }

    @Test func pastDaysUseTheirOwnDayString() {
        let date = Calendar.current.date(from: DateComponents(year: 2026, month: 3, day: 7))!
        #expect(ExchangeRateService.dayString(date) == "2026-03-07")
    }

    @Test func draftAmountIsConvertedToHome() {
        let draft = ExpenseDraft()
        draft.amountText = "200"
        draft.useCurrency(foreign, fee: Decimal(string: "2.5"))
        #expect(draft.typedAmount == 200)
        #expect(draft.amount == nil)
        draft.rateText = "1.092"
        #expect(draft.amount == Decimal(string: "223.86")!)
        draft.feeText = "120"
        #expect(draft.amount == nil)
        #expect(!draft.isValid)
    }

    @Test func homeCurrencyIsNotForeign() {
        let draft = ExpenseDraft()
        draft.amountText = "50"
        draft.useCurrency(AppCurrency.code)
        #expect(!draft.isForeign)
        #expect(draft.amount == 50)
        #expect(BudgetCurrency(code: AppCurrency.code, feePercent: 2) == nil)
    }

    @Test func todaysRateDoesNotReplaceATypedOne() {
        let draft = ExpenseDraft()
        draft.useCurrency(foreign)
        draft.applyQuote(.init(rate: Decimal(string: "1.2")!, day: "2026-12-14", fetchedAt: Date()), for: foreign)
        #expect(draft.rateText == "1.2")
        #expect(draft.rateDay == "2026-12-14")
        draft.rateText = "1.3"
        draft.rateEdited = true
        draft.applyQuote(.init(rate: Decimal(string: "1.25")!, day: "2026-12-15", fetchedAt: Date()), for: foreign)
        #expect(draft.rateText == "1.3")
    }

    @Test func savesAndReloadsWhatWasPaid() {
        let draft = ExpenseDraft()
        draft.title = "Snorkel tour"
        draft.amountText = "200"
        draft.useCurrency(foreign, fee: Decimal(string: "2.5"))
        draft.rateText = "1.092"
        let expense = Expense(title: draft.trimmedTitle, amount: draft.amount!)
        draft.applyCurrency(to: expense)
        #expect(expense.foreignAmount == 200)
        #expect(expense.foreignCurrency == foreign)
        #expect(expense.exchangeRate == Decimal(string: "1.092")!)
        #expect(expense.feePercent == Decimal(string: "2.5")!)
        #expect(expense.isForeign)

        let reloaded = ExpenseDraft(expense: expense)
        #expect(reloaded.currencyCode == foreign)
        #expect(reloaded.amountText == "200")
        #expect(reloaded.amount == expense.amount)
        #expect(reloaded.currencyChosen)

        reloaded.useCurrency(nil)
        reloaded.applyCurrency(to: expense)
        #expect(expense.foreignAmount == nil)
        #expect(expense.foreignCurrency == nil)
        #expect(!expense.isForeign)
    }

    @Test func staleConversionIsIgnored() {
        let expense = Expense(title: "Dinner", amount: Decimal(string: "120.86")!)
        expense.foreignAmount = 100
        expense.foreignCurrency = foreign
        expense.exchangeRate = Decimal(string: "1.2086")!
        #expect(expense.isForeign)
        // Another build changed the amount without knowing about currencies.
        expense.amount = 90
        #expect(!expense.isForeign)
        #expect(expense.foreignAmountText == nil)
    }

    @Test func suggestionsAreInTheHomeCurrency() {
        let draft = ExpenseDraft()
        draft.useCurrency(foreign)
        draft.apply(ExpenseSuggestion(title: "Coffee", amount: 5, group: nil, friend: nil, paidByMe: true, splitType: .equally, count: 3, lastUsed: Date()))
        #expect(!draft.isForeign)
        #expect(draft.currencyChosen)
    }

    @Test func readsTheRateResponse() {
        let data = Data(#"{"amount":1.0,"base":"AUD","date":"2026-12-14","rates":{"NZD":1.2086}}"#.utf8)
        let parsed = ExchangeRateService.parse(data, to: "NZD")
        #expect(parsed?.rate == Decimal(string: "1.2086")!)
        #expect(parsed?.day == "2026-12-14")
        #expect(ExchangeRateService.parse(data, to: "USD") == nil)
        #expect(ExchangeRateService.parse(Data("nope".utf8), to: "NZD") == nil)
    }
}
