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
    @AppStorage(ApplePayCaptureStatus.firstCaptureSeenKey) private var firstCaptureSeen = false

    /// The first payment the automation delivered: say the setup works, once.
    private var showsFirstCaptureNote: Bool {
        !firstCaptureSeen && ApplePayCaptureStatus.load().lastDate != nil
    }

    private var toCategorize: [Expense] {
        expenses.filter(\.needsCategorizing)
    }

    var body: some View {
        Group {
            if !pendingExpenses.isEmpty {
                Section {
                    if showsFirstCaptureNote {
                        FirstCaptureNote {
                            firstCaptureSeen = true
                        }
                    }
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
                            .tint(Color.dbAccent)
                        }
                    }
                    .dbCardRow()
                } header: {
                    SectionLabel("Pending · \(pendingExpenses.count)")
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
                    SectionLabel("To categorize · \(toCategorize.count)")
                } footer: {
                    Text("Tap to pick a budget so your share counts in Expenses, or swipe to skip.")
                }
            }
        }
    }
}

/// Shown above the first captured payment until the person closes it.
private struct FirstCaptureNote: View {
    let onClose: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "checkmark.circle.fill")
                .font(.title3)
                .foregroundStyle(Color.dbPositive)
            VStack(alignment: .leading, spacing: 4) {
                Text("Apple Pay Import works!")
                    .font(.subheadline.weight(.semibold))
                Text("Each Apple Pay payment you make will show up here, ready to log.")
                    .font(.caption)
                    .foregroundStyle(Color.dbMuted)
            }
            Spacer(minLength: 0)
            Button("Got it", systemImage: "xmark", action: onClose)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .foregroundStyle(Color.dbMuted)
                .accessibilityIdentifier("firstCaptureNoteClose")
        }
    }
}

private struct ToCategorizeRow: View {
    let expense: Expense

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "folder.badge.questionmark")
                .font(.subheadline)
                .foregroundStyle(Color.dbAccent)
                .frame(width: 36, height: 36)
                .background(Color.dbAccent.opacity(0.15), in: RoundedRectangle.dbTile(size: 36))
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(expense.title)
                    Spacer()
                    Text(expense.myShare, format: .currency(code: AppCurrency.code))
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
                    Text(pending.amount, format: .currency(code: pending.displayCurrencyCode))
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
