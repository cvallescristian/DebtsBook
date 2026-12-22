import Foundation
import SwiftData

/// "It was a refund", waiting for a yes. The words are worked out up front, since the confirmation
/// still shows after the expense or the pending payment is gone.
struct RefundRequest {
    let pending: PendingExpense
    let expense: Expense
    let title: String
    let message: String
    let successMessage: String
    let isFull: Bool

    init(pending: PendingExpense, expense: Expense) {
        self.pending = pending
        self.expense = expense
        let currency = pending.displayCurrencyCode
        let refund = pending.amount.formatted(.currency(code: currency))
        let paid = ExpenseRefund.paidAmount(of: expense)
        let day = expense.date.formatted(.dateTime.day().month())
        isFull = ExpenseRefund.isFull(pending.amount, of: expense)
        title = "Refund \(refund) from \(expense.title)?"
        var text: String
        if isFull {
            text = "This deletes the \(paid.formatted(.currency(code: currency))) expense from \(day)."
        } else {
            let left = (paid - pending.amount).formatted(.currency(code: currency))
            text = "The expense from \(day) goes from \(paid.formatted(.currency(code: currency))) to \(left)."
        }
        if let friend = expense.friend {
            text += " Your balance with \(friend.name) changes too."
        }
        message = text
        successMessage = isFull ? "Expense deleted" : "Expense updated"
    }
}

/// Deletes or reduces the refunded expense, with its Activity, and removes the pending payment.
@MainActor
func applyRefund(_ request: RefundRequest, in context: ModelContext) {
    let expense = request.expense
    if request.isFull {
        deleteExpense(expense, in: context)
    } else {
        ExpenseRefund.reduce(expense, by: request.pending.amount)
        let activity = Activity(type: .updated, expenseTitle: expense.title, friendName: expense.friend?.name, amount: expense.loggedAmount, paidByMe: expense.paidByMe, expense: expense, friend: expense.friend)
        DataStore.insert(activity, into: context)
        if expense.friend?.linkedUserID != nil {
            Task { await ExpenseSyncService.shared.push(expense: expense) }
            Task { await ActivitySyncService.shared.push(activity: activity) }
        }
    }
    DataStore.delete(request.pending, from: context)
}
