import SwiftUI
import SwiftData

/// Sets an expense's group straight from a list, without the edit form. On a linked
/// friend's expense, any pick (None included) is a decision: it leaves "To categorize".
@MainActor
func assignGroup(_ group: ExpenseGroup?, to expense: Expense, in context: ModelContext) {
    if expense.group?.persistentModelID != group?.persistentModelID {
        // A label belongs to one budget.
        expense.label = nil
    }
    expense.group = group
    if expense.friend?.linkedUserID != nil {
        expense.groupDecided = true
        expense.groupNeedsSync = true
    }
    DataStore.commit(context)
}

/// Sets an expense's label (one of its budget's, or none) without the edit form.
@MainActor
func assignLabel(_ label: BudgetLabel?, to expense: Expense, in context: ModelContext) {
    expense.label = label
    if expense.friend?.linkedUserID != nil {
        expense.groupNeedsSync = true
    }
    DataStore.commit(context)
}

/// The groups as menu choices, checked on the expense's current one.
struct ExpenseGroupChoices: View {

    let expense: Expense
    let groups: [ExpenseGroup]

    @Environment(\.modelContext) private var modelContext

    private var selection: Binding<PersistentIdentifier?> {
        Binding {
            expense.group?.persistentModelID
        } set: { id in
            assignGroup(groups.first { $0.persistentModelID == id }, to: expense, in: modelContext)
        }
    }

    var body: some View {
        Picker("Budget", selection: selection) {
            Text("None").tag(nil as PersistentIdentifier?)
            ForEach(groups) { group in
                Text(group.name)
                    .tag(group.persistentModelID as PersistentIdentifier?)
            }
        }
    }
}
