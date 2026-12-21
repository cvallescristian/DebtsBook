import Foundation
import SwiftData

/// Saves a new expense from a filled-in draft, with its Activity, and removes the pending card
/// payment it came from. Used by New Expense and by one-tap logging of pending payments.
/// Returns nil when the draft can't be saved (no amount, or a friend expense without the friend).
@MainActor
@discardableResult
func saveNewExpense(from draft: ExpenseDraft, friends: [Friend], groups: [ExpenseGroup], replacing pending: PendingExpense?, in context: ModelContext) -> Expense? {
    guard let amount = draft.amount else { return nil }
    let friend = draft.isPersonal ? nil : friends.first { $0.persistentModelID == draft.friendID }
    guard draft.isPersonal || friend != nil else { return nil }
    let group = groups.first { $0.persistentModelID == draft.groupID }
    let expense = Expense(title: draft.trimmedTitle, amount: amount, friend: friend, group: group, paidByMe: draft.paidByMe, splitType: draft.splitType, date: draft.date, comment: draft.trimmedComment)
    expense.customOwedAmount = expense.splitType == .custom ? draft.customOwed : nil
    expense.sharedBudgetID = draft.sharedBudgetToSave(for: friend)
    draft.applyCurrency(to: expense)
    expense.label = group?.sortedLabels.first { $0.persistentModelID == draft.labelID }
    if let merchant = pending?.merchant.trimmingCharacters(in: .whitespacesAndNewlines), !merchant.isEmpty {
        expense.sourceMerchant = merchant
    }
    if expense.friend?.linkedUserID != nil {
        expense.groupDecided = true
        expense.groupNeedsSync = true
    }
    DataStore.insert(expense, into: context)
    let activity = Activity(type: .created, expenseTitle: expense.title, friendName: friend?.name, amount: expense.loggedAmount, paidByMe: draft.paidByMe, expense: expense, friend: friend)
    DataStore.insert(activity, into: context)
    if let pending {
        DataStore.delete(pending, from: context)
    }
    if expense.friend?.linkedUserID != nil {
        Task { await ExpenseSyncService.shared.push(expense: expense) }
        Task { await ActivitySyncService.shared.push(activity: activity) }
    }
    return expense
}
