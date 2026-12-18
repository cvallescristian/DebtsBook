import SwiftUI
import SwiftData

struct ExpenseEditView: View {

    let expense: Expense

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @Query(sort: \Friend.name) private var friends: [Friend]
    @Query(sort: \ExpenseGroup.name) private var groups: [ExpenseGroup]
    @Query private var expenses: [Expense]
    @Query private var budgets: [Budget]

    @State private var draft: ExpenseDraft
    @State private var showingDeleteConfirmation: Bool = false
    @FocusState private var focus: ExpenseForm.Field?

    init(expense: Expense) {
        self.expense = expense
        _draft = State(initialValue: ExpenseDraft(expense: expense))
    }

    private var budgetWarnings: [String] {
        guard let spendingAmount = draft.spendingAmount else { return [] }
        return exceededBudgetWarnings(budgets: budgets, expenses: expenses, amount: spendingAmount, date: draft.date, groupID: draft.groupID, excluding: expense.persistentModelID, groups: groups)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    ExpenseForm(draft: draft, friends: friends, groups: groups, warnings: budgetWarnings, focus: $focus)
                    Button(role: .destructive) {
                        showingDeleteConfirmation = true
                    } label: {
                        Label("Delete Expense", systemImage: "trash")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .dbSecondaryButton()
                    .tint(.dbNegative)
                }
                .padding(.horizontal)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
            .confirmationModal(
                isPresented: $showingDeleteConfirmation,
                title: "Delete \(expense.title)?",
                message: "This action cannot be undone.",
                confirmLabel: "Delete",
                successMessage: "Expense deleted",
                onConfirm: {
                    deleteExpense(expense, in: modelContext)
                },
                onDismiss: {
                    dismiss()
                }
            )
            .safeAreaInset(edge: .bottom) {
                Button {
                    save()
                } label: {
                    Label("Save changes", systemImage: "checkmark")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!draft.isValid)
                .padding(.horizontal)
                .padding(.bottom, 8)
            }
            .background(Color.dbBackground)
            .navigationTitle(Text("Edit Expense"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") {
                        focus = nil
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }

    private func save() {
        guard let amount = draft.amount else { return }
        let selectedFriend = friends.first { $0.persistentModelID == draft.friendID }
        let selectedGroup = groups.first { $0.persistentModelID == draft.groupID }
        guard draft.isPersonal || selectedFriend != nil else { return }
        let previousFriend = expense.friend
        let previousRemoteID = expense.remoteID
        let newFriend = draft.isPersonal ? nil : selectedFriend
        let friendChanged = previousFriend?.persistentModelID != newFriend?.persistentModelID
        let selectedLabel = selectedGroup?.sortedLabels.first { $0.persistentModelID == draft.labelID }
        let groupChanged = expense.group?.persistentModelID != selectedGroup?.persistentModelID
            || expense.label?.persistentModelID != selectedLabel?.persistentModelID
        expense.title = draft.trimmedTitle
        expense.amount = amount
        expense.date = draft.date
        expense.friend = newFriend
        expense.group = selectedGroup
        expense.label = selectedLabel
        expense.paidByMe = draft.paidByMe
        expense.splitType = draft.splitType
        expense.customOwedAmount = draft.splitType == .custom ? draft.customOwed : nil
        expense.comment = draft.trimmedComment
        expense.sharedBudgetID = draft.sharedBudgetToSave(for: newFriend)
        draft.applyCurrency(to: expense)
        if newFriend?.linkedUserID != nil && (groupChanged || friendChanged) {
            expense.groupDecided = true
            expense.groupNeedsSync = true
        }
        let updateActivity = Activity(type: .updated, expenseTitle: expense.title, friendName: newFriend?.name, amount: expense.loggedAmount, paidByMe: expense.paidByMe, expense: expense, friend: newFriend)
        DataStore.insert(updateActivity, into: modelContext)
        if friendChanged, previousFriend?.linkedUserID != nil, let previousRemoteID {
            // The expense moved off a connected friend — its old remote row belongs to a
            // connection it's no longer part of. Clear the id so a push under the new friend
            // (if any) creates a fresh row instead of re-upserting into the old connection.
            expense.remoteID = nil
            Task { await ExpenseSyncService.shared.delete(remoteID: previousRemoteID) }
        }
        if expense.friend?.linkedUserID != nil {
            Task { await ExpenseSyncService.shared.push(expense: expense) }
            Task { await ActivitySyncService.shared.push(activity: updateActivity) }
        }
        dismiss()
    }

}

/// Logs the delete, removes the linked friend's copy, then deletes locally.
func deleteExpense(_ expense: Expense, in modelContext: ModelContext) {
    let deleteActivity = Activity(type: .deleted, expenseTitle: expense.title, friendName: expense.friend?.name, amount: expense.loggedAmount, paidByMe: expense.paidByMe, friend: expense.friend)
    DataStore.insert(deleteActivity, into: modelContext)
    let remoteID = expense.remoteID
    if expense.friend?.linkedUserID != nil, let remoteID {
        Task { await ExpenseSyncService.shared.delete(remoteID: remoteID) }
        Task { await ActivitySyncService.shared.push(activity: deleteActivity) }
    }
    DataStore.delete(expense, from: modelContext)
}


#Preview {
    ExpenseEditView(expense: Expense(title: "Groceries", amount: 42.50, friend: PreviewSampleData.friend, paidByMe: true))
        .modelContainer(PreviewSampleData.container)
}
