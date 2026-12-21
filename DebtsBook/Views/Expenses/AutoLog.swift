import Foundation
import SwiftData

/// Logs pending payments from shops you trusted (`AutoLogRules`), and undoes that.
@MainActor
enum AutoLog {
    /// How long an auto-logged expense stays in To review, where it can be undone in one tap.
    nonisolated static let reviewWindow: TimeInterval = 3 * 24 * 60 * 60

    /// Logs each pending payment from a trusted shop the way you usually log it there.
    /// Skips payments you put back with Undo, foreign payments with no rate yet, and any shop
    /// whose usual is shared with a friend. Returns how many it logged.
    @discardableResult
    static func run(in context: ModelContext, defaults: UserDefaults = .standard) -> Int {
        let trusted = AutoLogRules.trusted(defaults)
        guard !trusted.isEmpty else { return 0 }
        let pending = (try? context.fetch(FetchDescriptor<PendingExpense>())) ?? []
        let candidates = pending.filter { !$0.skipAutoLog && trusted[ExpenseSuggestions.normalize($0.merchant)] != nil }
        guard !candidates.isEmpty else { return 0 }
        let expenses = (try? context.fetch(FetchDescriptor<Expense>())) ?? []
        let groups = (try? context.fetch(FetchDescriptor<ExpenseGroup>())) ?? []
        var logged = 0
        for payment in candidates {
            guard let usual = ExpenseSuggestions.usual(for: payment.merchant, in: expenses),
                  usual.group != nil, usual.friend == nil else { continue }
            let draft = ExpenseDraft(pending: payment, usual: usual)
            guard draft.isPersonal, draft.isValid else { continue }
            if let expense = saveNewExpense(from: draft, friends: [], groups: groups, replacing: payment, in: context) {
                expense.isAutoLogged = true
                logged += 1
            }
        }
        return logged
    }

    /// Puts an auto-logged expense back in Pending, where it waits for you to log it yourself.
    static func undo(_ expense: Expense, in context: ModelContext) {
        let payment = PendingExpense(
            merchant: expense.sourceMerchant ?? expense.title,
            amount: expense.foreignAmount ?? expense.amount,
            date: expense.date,
            currencyCode: expense.foreignCurrency
        )
        payment.skipAutoLog = true
        DataStore.insert(payment, into: context)
        deleteExpense(expense, in: context)
    }

    /// Auto-logged expenses still shown in To review, newest first.
    nonisolated static func recent(_ expenses: [Expense], now: Date = Date()) -> [Expense] {
        expenses
            .filter { $0.isAutoLogged && $0.createdAt > now.addingTimeInterval(-reviewWindow) }
            .sorted { $0.createdAt > $1.createdAt }
    }
}
