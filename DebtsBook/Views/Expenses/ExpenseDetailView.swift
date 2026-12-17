import SwiftUI
import SwiftData

struct ExpenseDetailView: View {

    let expense: Expense

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var showingEdit = false
    @State private var showingDeleteConfirmation = false
    @State private var addingLabelTo: ExpenseGroup?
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
            .sheet(item: $addingLabelTo) { group in
                LabelEditorSheet(group: group) { label in
                    assignLabel(label, to: expense, in: modelContext)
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
            if let friend = expense.friend {
                Section {
                    LabeledContent("With", value: friend.name)
                    LabeledContent("Paid by", value: expense.paidByMe ? "You" : friend.name)
                    LabeledContent("Split", value: expense.splitType.label)
                    if let budget = SharedBudgetService.shared.budget(id: expense.sharedBudgetID) {
                        LabeledContent("Shared budget", value: budget.name)
                    }
                    LabeledContent(expense.paidByMe ? "\(friend.name) owes you" : "You owe \(friend.name)") {
                        Text(expense.signedAmount, format: .currency(code: AppCurrency.code).sign(strategy: .always()))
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
                // A shared budget expense already shows its budget above; one kind of budget at a time.
                if !groups.isEmpty && expense.myShare > 0 && !expense.isInSharedBudget {
                    LabeledContent("Budget") {
                        Menu {
                            ExpenseGroupChoices(expense: expense, groups: groups)
                        } label: {
                            groupLabel
                        }
                        .tint(.primary)
                    }
                    if let group = expense.group {
                        LabeledContent("Label") {
                            Menu {
                                Picker("Label", selection: labelSelection) {
                                    Text("No label").tag(nil as PersistentIdentifier?)
                                    ForEach(group.sortedLabels) { label in
                                        Text(label.name).tag(label.persistentModelID as PersistentIdentifier?)
                                    }
                                }
                                Button("New Label", systemImage: "plus") {
                                    addingLabelTo = group
                                }
                            } label: {
                                labelLabel
                            }
                            .tint(.primary)
                        }
                        .accessibilityIdentifier("expenseLabel")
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
            if !expense.isPersonal {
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
                    DestructiveLabel("Delete Expense", systemImage: "trash")
                        .frame(maxWidth: .infinity)
                }
            }
            .dbCardRow()
        }
    }

    private var labelSelection: Binding<PersistentIdentifier?> {
        Binding {
            expense.label?.persistentModelID
        } set: { id in
            assignLabel(expense.group?.sortedLabels.first { $0.persistentModelID == id }, to: expense, in: modelContext)
        }
    }

    @ViewBuilder
    private var labelLabel: some View {
        if let label = expense.label {
            HStack(spacing: 8) {
                Circle()
                    .fill(label.color)
                    .frame(width: 10, height: 10)
                Text(label.name)
            }
        } else {
            Text("No label")
                .foregroundStyle(Color.dbMuted)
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
            if let conversion = conversionText {
                Text(conversion)
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(Color.dbMuted)
                    .multilineTextAlignment(.center)
            }
            HStack(spacing: 8) {
                Text(expense.isPersonal ? "Personal" : expense.paidByLabel)
                    .foregroundStyle(Color.dbMuted)
                SyncIcon(item: expense)
            }
            .font(.subheadline)
            if !expense.isPersonal {
                statusBadge
            }
        }
        .padding(.vertical, 8)
    }

    /// "Paid A$200.00 · rate 1.2086 + 2.5% fee" for an expense paid in another currency.
    private var conversionText: String? {
        guard let paid = expense.foreignAmountText, let rate = expense.exchangeRate else { return nil }
        var text = "Paid \(paid) · rate \(CurrencyConversion.rateText(rate))"
        if let fee = expense.feePercent, fee > 0 {
            text += " + \(ExpenseDraft.text(for: fee))% fee"
        }
        return text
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
