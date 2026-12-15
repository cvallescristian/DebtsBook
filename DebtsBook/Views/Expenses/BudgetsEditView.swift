import SwiftUI
import SwiftData

/// Edit Budgets: every budget in one place, in the same sections as the Expenses tab (budgets,
/// fixed, shared with friends). Tap one to open the Budget screen, swipe or − to delete, drag to
/// reorder. One Add budget for every kind.
struct BudgetsEditView: View {

    @Environment(\.modelContext) private var modelContext
    @AppStorage("fixedBudgetsOnTop") private var fixedBudgetsOnTop = false
    @Query(sort: \ExpenseGroup.name) private var groups: [ExpenseGroup]
    @Query private var budgets: [Budget]
    @Query private var expenses: [Expense]
    @Query(sort: \Friend.name) private var friends: [Friend]
    @State private var regular: [ExpenseGroup] = []
    @State private var fixed: [ExpenseGroup] = []
    @State private var editingGroup: ExpenseGroup?
    @State private var editingShared: SharedBudget?
    @State private var showingNew = false
    @State private var deletingGroup: ExpenseGroup?
    @State private var deletingShared: SharedBudget?
    private var sharedService = SharedBudgetService.shared

    init() {}

    private var weeklyTotal: Decimal {
        regular.compactMap { groupLimit(for: $0, period: .week, budgets: budgets) }.reduce(0, +)
    }

    private func friend(for budget: SharedBudget) -> Friend? {
        friends.first { $0.connectionID == budget.connectionID && $0.linkedUserID != nil }
    }

    private var sharedBudgets: [SharedBudget] {
        guard AuthService.shared.isSignedIn else { return [] }
        return sharedService.budgets.filter { friend(for: $0) != nil }
    }

    var body: some View {
        List {
            if !regular.isEmpty {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Your weekly total")
                            .font(.subheadline)
                        Text("\(weeklyTotal.formatted(.currency(code: AppCurrency.code))) a week · \(BudgetPeriod.month.convert(weeklyTotal, from: .week).formatted(.currency(code: AppCurrency.code))) a month")
                            .font(.headline.weight(.heavy))
                            .dbNumberStyle()
                        Text("Budgets only. Fixed and shared budgets don't count.")
                            .font(.caption)
                            .foregroundStyle(Color.dbMuted)
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(Color.dbAccent.opacity(0.12))
                }
            }

            if fixedBudgetsOnTop {
                fixedSection
                regularSection
            } else {
                regularSection
                fixedSection
            }

            if !sharedBudgets.isEmpty {
                Section {
                    ForEach(sharedBudgets) { budget in
                        Button {
                            editingShared = budget
                        } label: {
                            BudgetEditRow(name: budget.name, detail: friend(for: budget).map { "with \($0.name)" }, amount: budget.limit, unit: unit(for: budget)) {
                                SharedBudgetIcon(budget: budget, size: 36)
                            }
                        }
                        .tint(.primary)
                    }
                    .onDelete { offsets in
                        deletingShared = offsets.first.map { sharedBudgets[$0] }
                    }
                    .moveDisabled(true)
                } header: {
                    SectionLabel("Shared with friends")
                }
                .dbCardRow()
            }

            Section {
                Button {
                    showingNew = true
                } label: {
                    Label("Add budget", systemImage: "plus")
                        .font(.body.weight(.semibold))
                }
                .accessibilityIdentifier("addBudget")
            } footer: {
                Text("Tap a budget to change it. A budget can repeat each week, month or year, be one total like a trip, or be shared with a friend.")
            }
            .dbCardRow()

            if !fixed.isEmpty && !regular.isEmpty {
                Section {
                    Toggle("Show fixed budgets first", isOn: $fixedBudgetsOnTop)
                }
                .dbCardRow()
            }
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
        .sheet(item: $editingGroup) { group in
            BudgetEditorSheet(target: .personal(group))
        }
        .sheet(item: $editingShared) { budget in
            BudgetEditorSheet(target: .shared(budget))
        }
        .sheet(isPresented: $showingNew) {
            BudgetEditorSheet(target: .new(friend: nil))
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
        .confirmationModal(
            isPresented: Binding(get: { deletingShared != nil }, set: { if !$0 { deletingShared = nil } }),
            title: "Delete \(deletingShared?.name ?? "this shared budget")?",
            message: "It's removed for both of you. Its expenses stay as normal shared expenses.",
            confirmLabel: "Delete",
            successMessage: "Budget deleted",
            onConfirm: { await deleteShared() }
        )
    }

    @ViewBuilder
    private var regularSection: some View {
        if !regular.isEmpty {
            Section {
                ForEach(regular) { group in
                    groupRow(group)
                }
                .onMove { from, to in
                    regular.move(fromOffsets: from, toOffset: to)
                    BudgetOrder.save(regular + fixed)
                }
                .onDelete { offsets in
                    deletingGroup = offsets.first.map { regular[$0] }
                }
            } header: {
                SectionLabel("Budgets")
            }
            .dbCardRow()
        }
    }

    @ViewBuilder
    private var fixedSection: some View {
        if !fixed.isEmpty {
            Section {
                ForEach(fixed) { group in
                    groupRow(group)
                }
                .onMove { from, to in
                    fixed.move(fromOffsets: from, toOffset: to)
                    BudgetOrder.save(regular + fixed)
                }
                .onDelete { offsets in
                    deletingGroup = offsets.first.map { fixed[$0] }
                }
            } header: {
                SectionLabel("Fixed")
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

    private func unit(for budget: SharedBudget) -> String {
        budget.isFixed ? "total" : "/\(budget.period.shortName)"
    }

    private func refresh() {
        let sorted = BudgetOrder.sorted(groups)
        regular = sorted.filter { !$0.isFixedBudget }
        fixed = sorted.filter(\.isFixedBudget)
    }

    private func deleteShared() async -> Bool {
        guard let budget = deletingShared, await sharedService.delete(budget) else { return false }
        for expense in expenses where expense.sharedBudgetID == budget.id {
            expense.sharedBudgetID = nil
        }
        DataStore.commit(modelContext)
        return true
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
