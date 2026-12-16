import SwiftUI
import SwiftData

/// Edit Budgets: your own budgets in the same sections as the Expenses tab (repeating, limited, no
/// limit). Tap one
/// to open the Budget screen, swipe or − to delete, drag to reorder. Shared budgets live on a
/// friend's page.
struct BudgetsEditView: View {

    @Environment(\.modelContext) private var modelContext
    @Query(sort: \ExpenseGroup.name) private var groups: [ExpenseGroup]
    @Query private var budgets: [Budget]
    @Query private var expenses: [Expense]
    @State private var repeating: [ExpenseGroup] = []
    @State private var fixed: [ExpenseGroup] = []
    @State private var noLimit: [ExpenseGroup] = []
    @State private var editingGroup: ExpenseGroup?
    @State private var showingNew = false
    @State private var deletingGroup: ExpenseGroup?

    init() {}

    private var weeklyTotal: Decimal {
        repeating.compactMap { groupLimit(for: $0, period: .week, budgets: budgets) }.reduce(0, +)
    }

    var body: some View {
        List {
            if !repeating.isEmpty {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Your weekly total")
                            .font(.subheadline)
                        Text("\(weeklyTotal.formatted(.currency(code: AppCurrency.code))) a week · \(BudgetPeriod.month.convert(weeklyTotal, from: .week).formatted(.currency(code: AppCurrency.code))) a month")
                            .font(.headline.weight(.heavy))
                            .dbNumberStyle()
                        Text("Repeating budgets only. Limited budgets don't count.")
                            .font(.caption)
                            .foregroundStyle(Color.dbMuted)
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(Color.dbAccent.opacity(0.12))
                }
            }

            groupSection("Repeating", groups: $repeating)
            groupSection("Limited", groups: $fixed)
            groupSection("No limit", groups: $noLimit)

            Section {
                Button {
                    showingNew = true
                } label: {
                    Label("Add budget", systemImage: "plus")
                        .font(.body.weight(.semibold))
                }
                .accessibilityIdentifier("addBudget")
            } footer: {
                Text("Tap a budget to change it. A budget can repeat each week, month or year, or be one total like a trip.")
            }
            .dbCardRow()
        }
        .dbScreenBackground()
        .environment(\.editMode, .constant(.active))
        .navigationTitle("Edit Budgets")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: refresh)
        .onChange(of: groups.map(\.persistentModelID)) {
            refresh()
        }
        .onChange(of: groups.map(\.isFixedBudget)) {
            refresh()
        }
        .onChange(of: budgets.map(\.persistentModelID)) {
            refresh()
        }
        .sheet(item: $editingGroup) { group in
            BudgetEditorSheet(target: .personal(group))
        }
        .sheet(isPresented: $showingNew) {
            BudgetEditorSheet(target: .new(friend: nil), allowsSharing: false)
        }
        .confirmationModal(
            isPresented: Binding(get: { deletingGroup != nil }, set: { if !$0 { deletingGroup = nil } }),
            title: "Delete \(deletingGroup?.name ?? "budget")?",
            message: "Its expenses stay, but won't be in a budget anymore.",
            confirmLabel: "Delete",
            successMessage: "Budget deleted",
            onConfirm: {
                if let deletingGroup {
                    deleteGroup(deletingGroup, budgets: budgets, expenses: expenses, in: modelContext)
                }
            }
        )
    }

    @ViewBuilder
    private func groupSection(_ title: String, groups: Binding<[ExpenseGroup]>) -> some View {
        if !groups.wrappedValue.isEmpty {
            Section {
                ForEach(groups.wrappedValue) { group in
                    groupRow(group)
                }
                .onMove { from, to in
                    groups.wrappedValue.move(fromOffsets: from, toOffset: to)
                    BudgetOrder.save(repeating + fixed + noLimit)
                }
                .onDelete { offsets in
                    deletingGroup = offsets.first.map { groups.wrappedValue[$0] }
                }
            } header: {
                SectionLabel(title)
            }
            .dbCardRow()
        }
    }

    private func groupRow(_ group: ExpenseGroup) -> some View {
        let rhythm = BudgetRhythm.get(for: group) ?? .week
        let limit = group.fixedLimit ?? groupLimit(for: group, period: rhythm, budgets: budgets)
        let unit = group.isFixedBudget ? "total" : "/\(rhythm.shortName)"
        let detail = group.fixedStart.map { "since \($0.formatted(.dateTime.day().month(.abbreviated)))" }
        return Button {
            editingGroup = group
        } label: {
            BudgetEditRow(name: group.name, detail: detail, amount: limit, unit: unit) {
                GroupIcon(group: group, size: 36)
            }
        }
        .tint(.primary)
    }

    private func refresh() {
        let sorted = BudgetOrder.sorted(groups)
        let regular = sorted.filter { !$0.isFixedBudget }
        let hasLimit = { (group: ExpenseGroup) in groupLimit(for: group, period: .week, budgets: budgets) != nil }
        repeating = regular.filter(hasLimit)
        noLimit = regular.filter { !hasLimit($0) }
        fixed = sorted.filter(\.isFixedBudget)
    }
}

/// One line in Edit Budgets: icon, name (and who or since when), and the limit in a small box.
private struct BudgetEditRow<Icon: View>: View {
    let name: String
    let detail: String?
    let amount: Decimal?
    let unit: String
    @ViewBuilder let icon: () -> Icon

    var body: some View {
        HStack(spacing: DBMetrics.rowSpacing) {
            icon()
            VStack(alignment: .leading, spacing: 1) {
                Text(name)
                    .font(.body.weight(.medium))
                    .lineLimit(2)
                if let detail {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(Color.dbMuted)
                }
            }
            .layoutPriority(1)
            Spacer(minLength: 8)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                if let amount {
                    Text(amount, format: .currency(code: AppCurrency.code).precision(.fractionLength(0...2)))
                        .font(.dbAmount)
                        .dbNumberStyle()
                    Text(unit)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.dbMuted)
                } else {
                    Text("No limit")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.dbMuted)
                }
            }
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 10)
            .frame(minHeight: 36)
            .background(Color.dbBackground, in: RoundedRectangle(cornerRadius: DBMetrics.fieldRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: DBMetrics.fieldRadius, style: .continuous).strokeBorder(Color.dbSeparator))
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Edit budget")
    }
}

/// Renames a budget, keeping its device-only rhythm and order (keyed by name until it has synced).
func renameBudget(_ group: ExpenseGroup, to newName: String) {
    let rhythm = BudgetRhythm.get(for: group)
    let oldKey = BudgetOrder.groupKey(group)
    BudgetRhythm.set(nil, for: group)
    group.name = newName
    BudgetRhythm.set(rhythm, for: group)
    BudgetOrder.renameKey(from: oldKey, to: BudgetOrder.groupKey(group))
}

/// Removes a group and its limits; its expenses stay, just without a group.
func deleteGroup(_ group: ExpenseGroup, budgets: [Budget], expenses: [Expense], in context: ModelContext) {
    for budget in budgets where budget.group?.persistentModelID == group.persistentModelID {
        DataStore.delete(budget, from: context)
    }
    // Clear the link now rather than waiting for the nullify on save: signed out, nothing
    // saves, and the Expenses tab would read the deleted group's name and crash.
    for expense in expenses where expense.group?.persistentModelID == group.persistentModelID {
        expense.group = nil
    }
    BudgetRhythm.set(nil, for: group)
    DataStore.delete(group, from: context)
    DataStore.commit(context)
}
