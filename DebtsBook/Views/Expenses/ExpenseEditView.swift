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

    @State private var title: String
    @State private var amount: Decimal?
    @State private var date: Date
    @State private var isPersonal: Bool
    @State private var friendID: PersistentIdentifier?
    @State private var groupID: PersistentIdentifier?
    @State private var paidByMe: Bool
    @State private var splitType: SplitType
    @State private var comment: String
    @State private var showingDeleteConfirmation: Bool = false
    @FocusState private var isInputFocused: Bool

    init(expense: Expense) {
        self.expense = expense
        _title = State(initialValue: expense.title)
        _amount = State(initialValue: expense.amount)
        _date = State(initialValue: expense.date)
        _isPersonal = State(initialValue: expense.isPersonal)
        _friendID = State(initialValue: expense.friend?.persistentModelID)
        _groupID = State(initialValue: expense.group?.persistentModelID)
        _paidByMe = State(initialValue: expense.paidByMe)
        _splitType = State(initialValue: expense.splitType)
        _comment = State(initialValue: expense.comment ?? "")
    }

    private var selectedGroup: ExpenseGroup? {
        groups.first { $0.persistentModelID == groupID }
    }

    private var selectedFriend: Friend? {
        friends.first { $0.persistentModelID == friendID }
    }

    private var isSaveDisabled: Bool {
        title.isEmpty || amount == nil || (!isPersonal && friendID == nil)
    }

    private var budgetWarnings: [String] {
        guard let spendingAmount else { return [] }
        return exceededBudgetWarnings(budgets: budgets, expenses: expenses, amount: spendingAmount, date: date, groupID: groupID, excluding: expense.persistentModelID)
    }

    private var sharedShare: Decimal {
        Expense.myShare(of: amount ?? 0, splitType: splitType, paidByMe: paidByMe)
    }

    /// What this expense would add to Reports and budgets, or nil if it doesn't count there.
    private var spendingAmount: Decimal? {
        guard let amount else { return nil }
        if isPersonal {
            return amount
        }
        guard groupID != nil, sharedShare > 0 else { return nil }
        return sharedShare
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Title (e.g. Groceries)", text: $title)
                        .focused($isInputFocused)
                    TextField("Amount", value: $amount, format: .currency(code: "NZD"))
                        .keyboardType(.decimalPad)
                        .focused($isInputFocused)
                } header: {
                    SectionLabel("What?")
                }
                .dbCardRow()
                Section {
                    DatePicker("Date", selection: $date, displayedComponents: .date)
                } header: {
                    SectionLabel("When?")
                }
                .dbCardRow()
                Section {
                    Picker("Kind", selection: $isPersonal) {
                        Text("With a Friend").tag(false)
                        Text("Just Me").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
                .dbCardRow()
                if isPersonal && !groups.isEmpty {
                    ExpenseGroupSection(groups: groups, groupID: $groupID, sharedShare: nil)
                }
                if !isPersonal {
                    Section {
                        Picker("Friend", selection: $friendID) {
                            Text("Select").tag(nil as PersistentIdentifier?)
                            ForEach(friends) { friend in
                                Text(friend.name)
                                    .tag(friend.persistentModelID as PersistentIdentifier?)
                            }
                        }
                    } header: {
                        SectionLabel("Who?")
                    }
                    .dbCardRow()
                    if let selectedFriend {
                        Section {
                            SplitOptionsPicker(
                                amount: amount ?? 0,
                                friendName: selectedFriend.name,
                                paidByMe: $paidByMe,
                                splitType: $splitType
                            )
                        } header: {
                            SectionLabel("How was this expense split?")
                        }
                        .dbCardRow()
                        if !groups.isEmpty {
                            ExpenseGroupSection(groups: groups, groupID: $groupID, sharedShare: sharedShare)
                        }
                    }
                }
                Section {
                    TextField("Optional comment", text: $comment, axis: .vertical)
                        .lineLimit(2, reservesSpace: true)
                        .focused($isInputFocused)
                } header: {
                    SectionLabel("Comment")
                }
                .dbCardRow()
                if !budgetWarnings.isEmpty {
                    Section {
                        ForEach(budgetWarnings, id: \.self) { warning in
                            Label(warning, systemImage: "exclamationmark.triangle.fill")
                                .foregroundColor(.orange)
                        }
                    }
                    .dbCardRow()
                }
                Section {
                    Button("Delete Expense", role: .destructive) {
                        showingDeleteConfirmation = true
                    }
                }
                .dbCardRow()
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
                Button("Save Changes") {
                    save()
                }
                .font(.title3.bold())
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(isSaveDisabled)
                .padding()
            }
            .dbScreenBackground()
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
                        isInputFocused = false
                    }
                }
            }
        }
    }

    private func save() {
        guard let amount else { return }
        guard isPersonal || selectedFriend != nil else { return }
        let trimmedComment = comment.trimmingCharacters(in: .whitespacesAndNewlines)
        let previousFriend = expense.friend
        let previousRemoteID = expense.remoteID
        let newFriend = isPersonal ? nil : selectedFriend
        let friendChanged = previousFriend?.persistentModelID != newFriend?.persistentModelID
        let groupChanged = expense.group?.persistentModelID != selectedGroup?.persistentModelID
        expense.title = title
        expense.amount = amount
        expense.date = date
        expense.friend = newFriend
        expense.group = selectedGroup
        expense.paidByMe = paidByMe
        expense.splitType = splitType
        expense.comment = trimmedComment.isEmpty ? nil : trimmedComment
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
