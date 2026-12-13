import SwiftUI
import SwiftData

struct ExpenseRow: View {

    let expense: Expense
    /// Off when the list is already grouped by day.
    var showsDate = true

    var body: some View {
        // A delete (sign out, Reset App) can redraw this row before its list drops it.
        if expense.isDeleted || expense.modelContext == nil {
            EmptyView()
        } else {
            row
        }
    }

    private var row: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(expense.title)
                if let comment = expense.comment, !comment.isEmpty {
                    Image(systemName: "book.closed.fill")
                        .foregroundStyle(Color.dbMuted)
                        .font(.caption)
                }
                Spacer()
                if expense.isPersonal || expense.isInSharedBudget {
                    AmountText(amount: expense.amount)
                } else {
                    AmountText(amount: expense.signedAmount, tone: expense.paidByMe ? .positive : .negative, showsSign: true)
                }
            }
            HStack {
                Text(expense.isPersonal ? "Personal" : expense.paidByLabel)
                if showsDate {
                    Text(expense.date, format: .dateTime.day().month().year())
                        .foregroundStyle(Color.dbMuted)
                }
                SyncIcon(item: expense)
                Spacer()
                if expense.isInSharedBudget {
                    Text("Shared budget")
                        .foregroundStyle(Color.dbMuted)
                } else if !expense.isPersonal {
                    Text(expense.isSettled ? "Paid" : "Unpaid")
                        .foregroundColor(expense.isSettled ? .dbPositive : .orange)
                }
            }
            .font(.caption)
        }
    }
}


extension View {
    @ViewBuilder
    func settleSwipeAction(for expense: Expense, in modelContext: ModelContext) -> some View {
        if expense.isPersonal || expense.isInSharedBudget {
            self
        } else {
            settleSwipeActionContent(for: expense, in: modelContext)
        }
    }

    private func settleSwipeActionContent(for expense: Expense, in modelContext: ModelContext) -> some View {
        swipeActions {
            Button {
                toggleSettled(for: expense, in: modelContext)
            } label: {
                Label(
                    expense.isSettled ? "Mark Unpaid" : "Mark Paid",
                    systemImage: expense.isSettled ? "arrow.uturn.backward" : "checkmark"
                )
            }
            .tint(expense.isSettled ? .orange : .dbPositive)
        }
    }
}

/// Toggles `isSettled` and keeps the Activity log in sync: marking paid logs a `.paid` entry,
/// marking unpaid again removes that same entry instead of logging a separate "unpaid" event.
func toggleSettled(for expense: Expense, in modelContext: ModelContext) {
    let isConnected = expense.friend?.linkedUserID != nil
    if expense.isSettled {
        expense.isSettled = false
        let descriptor = FetchDescriptor<Activity>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        if let activities = try? modelContext.fetch(descriptor),
           let lastPaidActivity = activities.first(where: { $0.type == .paid && $0.expense?.persistentModelID == expense.persistentModelID }) {
            let remoteID = lastPaidActivity.remoteID
            if isConnected, let remoteID {
                Task { await ActivitySyncService.shared.delete(remoteID: remoteID) }
            }
            DataStore.delete(lastPaidActivity, from: modelContext)
        }
    } else {
        expense.isSettled = true
        let activity = Activity(type: .paid, expenseTitle: expense.title, friendName: expense.friend?.name, amount: expense.owedAmount, paidByMe: expense.paidByMe, expense: expense, friend: expense.friend)
        DataStore.insert(activity, into: modelContext)
        if isConnected {
            Task { await ActivitySyncService.shared.push(activity: activity) }
        }
    }
    if isConnected {
        Task { await ExpenseSyncService.shared.push(expense: expense) }
    }
    DataStore.commit(modelContext)
}


#Preview {
    List {
        ExpenseRow(expense: Expense(title: "Groceries", amount: 42.50, friend: PreviewSampleData.friend, paidByMe: true, comment: "Split for the weekend BBQ"))
        ExpenseRow(expense: Expense(title: "Movie tickets", amount: 18, friend: PreviewSampleData.friend, paidByMe: false))
        ExpenseRow(expense: Expense(title: "Coffee", amount: 5.5))
    }
}
