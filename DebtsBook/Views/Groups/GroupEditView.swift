import SwiftUI
import SwiftData

struct GroupEditView: View {

    let group: ExpenseGroup
    var onDelete: () -> Void = {}

    @State private var name: String
    @State private var colorName: String?
    @State private var iconName: String?
    @State private var showingDeleteConfirmation: Bool = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @FocusState private var isInputFocused: Bool
    @Query private var budgets: [Budget]
    @Query private var expenses: [Expense]

    init(group: ExpenseGroup, onDelete: @escaping () -> Void = {}) {
        self.group = group
        self.onDelete = onDelete
        _name = State(initialValue: group.name)
        _colorName = State(initialValue: group.displayColorName)
        _iconName = State(initialValue: group.iconName)
    }

    var body: some View {
        NavigationStack {
            Form {
                GroupStylePreview(name: name, colorName: colorName, iconName: iconName)

                TextField("Name", text: $name)
                    .focused($isInputFocused)

                GroupStyleSections(name: name, colorName: $colorName, iconName: $iconName)

                Section {
                    Button(role: .destructive) {
                        showingDeleteConfirmation = true
                    } label: {
                        DestructiveLabel("Delete Budget", systemImage: "trash")
                    }
                }
                .dbCardRow()
            }
            .scrollDismissesKeyboard(.interactively)
            .confirmationModal(
                isPresented: $showingDeleteConfirmation,
                title: "Delete \(group.name)?",
                message: "This action cannot be undone.",
                confirmLabel: "Delete",
                successMessage: "\(group.name) deleted",
                onConfirm: {
                    delete()
                },
                onDismiss: {
                    dismiss()
                    onDelete()
                }
            )
            .dbScreenBackground()
            .navigationTitle(Text("Edit Budget"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        save()
                    }
                    .disabled(name.isEmpty)
                    .tint(Color.dbAccent)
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
        group.name = name
        group.colorName = colorName
        group.iconName = iconName
        DataStore.commit(modelContext)
        dismiss()
    }

    private func delete() {
        // Budget.group nullifies on delete, which would turn this group's budgets into overall ones.
        for budget in budgets where budget.group?.persistentModelID == group.persistentModelID {
            DataStore.delete(budget, from: modelContext)
        }
        // Clear the link now rather than waiting for the nullify on save: signed out, nothing
        // saves, and Reports would read the deleted group's name and crash.
        for expense in expenses where expense.group?.persistentModelID == group.persistentModelID {
            expense.group = nil
        }
        DataStore.delete(group, from: modelContext)
    }
}


#Preview {
    GroupEditView(group: ExpenseGroup(name: "Food"))
}
