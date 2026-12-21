import SwiftUI
import SwiftData

struct ExpenseNewView: View {

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @Query(sort: \Friend.name) private var friends: [Friend]
    @Query(sort: \ExpenseGroup.name) private var groups: [ExpenseGroup]
    @Query private var expenses: [Expense]
    @Query private var budgets: [Budget]

    @State private var draft = ExpenseDraft()
    @FocusState private var focus: ExpenseForm.Field?

    private let pending: PendingExpense?
    /// Pending payments arrive with a title and amount, so they skip title suggestions; instead they
    /// start with the budget, label, friend and split you usually use for that merchant.
    private var learnsFromHistory: Bool { pending == nil }
    @State private var appliedHistory = false

    init(friend: Friend? = nil, pending: PendingExpense? = nil, startsWithFriend: Bool = false, group: ExpenseGroup? = nil, sharedBudget: SharedBudget? = nil) {
        self.pending = pending
        let draft = ExpenseDraft()
        draft.groupID = group?.persistentModelID
        draft.sharedBudgetID = sharedBudget?.id
        draft.friendID = friend?.persistentModelID
        // Signed out, expenses are only "Just me": friends need an account.
        draft.isPersonal = !AuthService.shared.isSignedIn || (friend == nil && !startsWithFriend)
        if let pending {
            draft.title = pending.merchant
            draft.amountText = ExpenseDraft.text(for: pending.amount)
            // Paid abroad: start in that currency so today's rate converts it.
            draft.useCurrency(pending.currencyCode)
            draft.currencyChosen = true
            draft.date = pending.date
        }
        _draft = State(initialValue: draft)
    }

    /// Learned once when the screen opens; learning reads every expense, too slow for each redraw.
    @State private var suggestions: [ExpenseSuggestion] = []

    private var budgetWarnings: [String] {
        guard let spendingAmount = draft.spendingAmount else { return [] }
        return exceededBudgetWarnings(budgets: budgets, expenses: expenses, amount: spendingAmount, date: draft.date, groupID: draft.groupID, groups: groups)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                ExpenseForm(draft: draft, friends: friends, groups: groups, suggestions: suggestions, warnings: budgetWarnings, focus: $focus)
                    .padding(.horizontal)
                    .padding(.top, 8)
                    .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
            .onAppear {
                if learnsFromHistory && suggestions.isEmpty {
                    suggestions = ExpenseSuggestions.learn(from: expenses)
                }
                if let pending, !appliedHistory {
                    appliedHistory = true
                    if let usual = ExpenseSuggestions.usual(for: pending.merchant, in: expenses) {
                        draft.applyPendingHistory(usual)
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    save()
                } label: {
                    Label("Add expense", systemImage: "plus")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!draft.isValid)
                .padding(.horizontal)
                .padding(.bottom, 8)
                .accessibilityIdentifier("addExpenseButton")
            }
            .background(Color.dbBackground)
            .navigationTitle("New Expense")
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
        .presentationBackground(Color.dbBackground)
    }

    private func save() {
        guard saveNewExpense(from: draft, friends: friends, groups: groups, replacing: pending, in: modelContext) != nil else { return }
        dismiss()
    }
}

#Preview {
    ExpenseNewView()
        .modelContainer(PreviewSampleData.container)
}
