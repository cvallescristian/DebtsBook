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
        let candidates = pending.filter { isCandidate($0, trusted: trusted) }
        guard !candidates.isEmpty else { return 0 }
        let expenses = (try? context.fetch(FetchDescriptor<Expense>())) ?? []
        let groups = (try? context.fetch(FetchDescriptor<ExpenseGroup>())) ?? []
        var logged = 0
        for payment in candidates {
            guard let draft = draft(for: payment, expenses: expenses, trusted: trusted) else { continue }
            if let expense = saveNewExpense(from: draft, friends: [], groups: groups, replacing: payment, in: context) {
                expense.isAutoLogged = true
                logged += 1
            }
        }
        return logged
    }

    private static func isCandidate(_ payment: PendingExpense, trusted: [String: String]) -> Bool {
        !payment.skipAutoLog && trusted[ExpenseSuggestions.normalize(payment.merchant)] != nil
    }

    /// The expense `run` would save for this payment, or nil when it waits for you.
    private static func draft(for payment: PendingExpense, expenses: [Expense], trusted: [String: String]) -> ExpenseDraft? {
        guard isCandidate(payment, trusted: trusted),
              let usual = ExpenseSuggestions.usual(for: payment.merchant, in: expenses),
              usual.group != nil, usual.friend == nil else { return nil }
        let draft = ExpenseDraft(pending: payment, usual: usual)
        return draft.isPersonal && draft.isValid ? draft : nil
    }

    /// Whether this pending payment gets logged by itself the next time the app opens, so there's
    /// nothing to ask or remind about.
    static func willLog(_ payment: PendingExpense, expenses: [Expense], defaults: UserDefaults = .standard) -> Bool {
        draft(for: payment, expenses: expenses, trusted: AutoLogRules.trusted(defaults)) != nil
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
