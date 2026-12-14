import SwiftUI
import SwiftData

struct ExpenseDetailView: View {

    let expense: Expense

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var showingEdit = false
    @State private var showingDeleteConfirmation = false
    @Query(sort: \ExpenseGroup.name) private var groups: [ExpenseGroup]

    /// Deleting from the edit sheet leaves this view holding a removed model.
    private var isGone: Bool {
        expense.isDeleted || expense.modelContext == nil
    }

    var body: some View {
        NavigationStack {
            Group {
                if isGone {
                    Color.clear
                } else {
                    content
                }
            }
            .dbScreenBackground()
            .navigationTitle("Expense")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Edit", systemImage: "pencil") {
                        showingEdit = true
                    }
                    .labelStyle(.titleAndIcon)
                    .disabled(isGone)
                }
            }
            .sheet(isPresented: $showingEdit, onDismiss: {
                if isGone {
                    dismiss()
                }
            }) {
                ExpenseEditView(expense: expense)
            }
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
                    if isGone {
                        dismiss()
                    }
                }
            )
        }
    }

    private var content: some View {
        List {
            Section {
                header
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
            }
            if let friend = expense.friend, expense.isInSharedBudget {
                Section {
                    LabeledContent("With", value: friend.name)
                    LabeledContent("Paid by", value: expense.paidByMe ? "You" : friend.name)
                    LabeledContent("Shared budget", value: SharedBudgetService.shared.budget(id: expense.sharedBudgetID)?.name ?? "Shared budget")
                } header: {
                    SectionLabel("Shared")
                } footer: {
                    Text("Shared budget expenses don't change what you and \(friend.name) owe each other.")
                }
                .dbCardRow()
            } else if let friend = expense.friend {
                Section {
                    LabeledContent("With", value: friend.name)
                    LabeledContent("Paid by", value: expense.paidByMe ? "You" : friend.name)
                    LabeledContent("Split", value: expense.splitType.label)
                    LabeledContent(expense.paidByMe ? "\(friend.name) owes you" : "You owe \(friend.name)") {
                        Text(expense.owedAmount, format: .currency(code: AppCurrency.code))
                            .dbNumberStyle()
                            .foregroundStyle(expense.paidByMe ? .dbPositive : .dbNegative)
                    }
                    LabeledContent("Your share") {
                        Text(expense.myShare, format: .currency(code: AppCurrency.code))
                            .dbNumberStyle()
                    }
                } header: {
                    SectionLabel("Split")
                }
                .dbCardRow()
            }
            Section {
                LabeledContent("Date") {
                    Text(expense.date, format: .dateTime.weekday(.wide).day().month(.wide).year())
                }
                // Hidden like the old row chip: no groups, or none of a shared expense is your spending.
                if !groups.isEmpty && expense.myShare > 0 {
                    LabeledContent("Budget") {
                        Menu {
                            ExpenseGroupChoices(expense: expense, groups: groups)
                        } label: {
                            groupLabel
                        }
                        .tint(.primary)
                    }
                }
                if let comment = expense.comment, !comment.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Comment")
                            .font(.caption)
                            .foregroundStyle(Color.dbMuted)
                        Text(comment)
                    }
                }
            } header: {
                SectionLabel("Details")
            }
            .dbCardRow()
            if !expense.isPersonal && !expense.isInSharedBudget {
                Section {
                    Button {
                        toggleSettled(for: expense, in: modelContext)
                    } label: {
                        Label(
                            expense.isSettled ? "Mark Unpaid" : "Mark Paid",
                            systemImage: expense.isSettled ? "arrow.uturn.backward" : "checkmark"
                        )
                    }
                    .tint(expense.isSettled ? .orange : .dbPositive)
                    // Keep the icon the same color as the text.
                    .foregroundStyle(expense.isSettled ? Color.orange : Color.dbPositive)
                }
                .dbCardRow()
            }
            Section {
                Button(role: .destructive) {
                    showingDeleteConfirmation = true
                } label: {
                    Label("Delete Expense", systemImage: "trash")
                        .frame(maxWidth: .infinity)
                }
            }
            .dbCardRow()
        }
    }

    @ViewBuilder
    private var groupLabel: some View {
        if let group = expense.group {
            HStack(spacing: 8) {
                GroupIcon(group: group, size: 24)
                Text(group.name)
            }
        } else {
            Text("No budget")
                .foregroundStyle(Color.dbMuted)
        }
    }

    private var header: some View {
        VStack(spacing: 8) {
            Text(expense.title)
                .font(.title2.weight(.heavy))
                .multilineTextAlignment(.center)
            Text(expense.amount, format: .currency(code: AppCurrency.code))
                .dbNumberStyle()
                .font(.dbHeroNumber)
                .contentTransition(.numericText())
            HStack(spacing: 8) {
                Text(expense.isPersonal ? "Personal" : expense.paidByLabel)
                    .foregroundStyle(Color.dbMuted)
                SyncIcon(item: expense)
            }
            .font(.subheadline)
            if !expense.isPersonal && !expense.isInSharedBudget {
                statusBadge
            }
        }
        .padding(.vertical, 8)
    }

    private var statusBadge: some View {
        let color: Color = expense.isSettled ? .dbPositive : .orange
        return Label(
            expense.isSettled ? "Paid" : "Unpaid",
            systemImage: expense.isSettled ? "checkmark.circle.fill" : "clock.fill"
        )
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(color)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(color.opacity(0.15), in: Capsule())
        .accessibilityIdentifier("expenseStatusBadge")
    }
}


#Preview {
    ExpenseDetailView(expense: Expense(title: "Groceries", amount: 42.50, friend: PreviewSampleData.friend, paidByMe: true, comment: "Split for the weekend BBQ"))
        .modelContainer(PreviewSampleData.container)
}
