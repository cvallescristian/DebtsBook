import SwiftUI
import SwiftData

/// Pending card payments and shared expenses waiting for a group, shown at the top of Expenses.
struct ExpenseInboxSections: View {
    /// Owned by the screen: a sheet attached inside List rows doesn't present reliably.
    @Binding var loggingPending: PendingExpense?
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Expense.date, order: .reverse) private var expenses: [Expense]
    @Query(sort: \PendingExpense.date, order: .reverse) private var pendingExpenses: [PendingExpense]
    @Query(sort: \ExpenseGroup.name) private var groups: [ExpenseGroup]

    private var toCategorize: [Expense] {
        expenses.filter(\.needsCategorizing)
    }

    var body: some View {
        Group {
            if !pendingExpenses.isEmpty {
                Section {
                    ForEach(pendingExpenses) { pending in
                        Button {
                            loggingPending = pending
                        } label: {
                            PendingExpenseRow(pending: pending)
                        }
                        .tint(.primary)
                        .accessibilityIdentifier("pendingExpenseRow")
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                DataStore.delete(pending, from: modelContext)
                            } label: {
                                Label("Dismiss", systemImage: "xmark")
                            }
                        }
                        .swipeActions(edge: .leading) {
                            Button {
                                loggingPending = pending
                            } label: {
                                Label("Log", systemImage: "square.and.pencil")
                            }
                            .tint(Color.accentColor)
                        }
                    }
                    .dbCardRow()
                } header: {
                    Label("Pending · \(pendingExpenses.count)", systemImage: "clock")
                } footer: {
                    Text("Tap to log as an expense, or swipe to dismiss.")
                }
            }

            if !toCategorize.isEmpty {
                Section {
                    ForEach(toCategorize) { expense in
                        Menu {
                            ExpenseGroupChoices(expense: expense, groups: groups)
                        } label: {
                            ToCategorizeRow(expense: expense)
                        }
                        .tint(.primary)
                        .accessibilityIdentifier("toCategorizeRow")
                        .swipeActions(edge: .trailing) {
                            Button {
                                assignGroup(nil, to: expense, in: modelContext)
                            } label: {
                                Label("Skip", systemImage: "xmark")
                            }
                            .tint(.gray)
                        }
                    }
                    .dbCardRow()
                } header: {
                    Label("To categorize · \(toCategorize.count)", systemImage: "tray")
                } footer: {
                    Text("Tap to pick a group so your share counts in Expenses, or swipe to skip.")
                }
            }
        }
    }
}

private struct ToCategorizeRow: View {
    let expense: Expense

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "folder.badge.questionmark")
                .font(.subheadline)
                .foregroundStyle(Color.accentColor)
                .frame(width: 36, height: 36)
                .background(Color.accentColor.opacity(0.15), in: RoundedRectangle.dbTile(size: 36))
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(expense.title)
                    Spacer()
                    Text(expense.myShare, format: .currency(code: "NZD"))
                        .dbNumberStyle()
                }
                HStack {
                    Text(expense.paidByLabel)
                    Text(expense.date, format: .dateTime.day().month().year())
                    Spacer()
                    Text("Your share")
                }
                .font(.caption)
                .foregroundStyle(Color.dbMuted)
            }
        }
        .contentShape(Rectangle())
    }
}

private struct PendingExpenseRow: View {
    let pending: PendingExpense

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "creditcard.fill")
                .font(.subheadline)
                .foregroundStyle(.orange)
                .frame(width: 36, height: 36)
                .background(.orange.opacity(0.15), in: RoundedRectangle.dbTile(size: 36))
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(pending.merchant)
                    Spacer()
                    Text(pending.amount, format: .currency(code: "NZD"))
                        .dbNumberStyle()
                }
                HStack {
                    Text(subtitle)
                        .foregroundStyle(Color.dbMuted)
                    Spacer()
                    Text("Pending")
                        .foregroundColor(.orange)
                }
                .font(.caption)
            }
        }
    }

    private var subtitle: String {
        let date = pending.date.formatted(date: .abbreviated, time: .shortened)
        guard let card = pending.cardName, !card.isEmpty else { return date }
        return "\(card) · \(date)"
    }
}
