import SwiftUI
import SwiftData

/// Edit budgets: one line per group (name and its limit), remove, reorder, add. Tapping a group opens
/// its limit with linked week / month / year fields.
struct BudgetsEditView: View {

    @Environment(\.modelContext) private var modelContext
    @Query(sort: \ExpenseGroup.name) private var groups: [ExpenseGroup]
    @Query private var budgets: [Budget]
    @Query private var expenses: [Expense]
    @State private var ordered: [ExpenseGroup] = []
    @State private var editingLimit: ExpenseGroup?
    @State private var showingGroupNew = false
    @State private var deletingGroup: ExpenseGroup?

    private var weeklyTotal: Decimal {
        groups.compactMap { groupLimit(for: $0, period: .week, budgets: budgets) }.reduce(0, +)
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Total budget")
                        .font(.subheadline)
                    Text("\(weeklyTotal.formatted(.currency(code: "NZD"))) a week · \(BudgetPeriod.month.convert(weeklyTotal, from: .week).formatted(.currency(code: "NZD"))) a month")
                        .font(.headline.weight(.heavy))
                        .dbNumberStyle()
                    Text("The sum of your groups.")
                        .font(.caption)
                        .foregroundStyle(Color.dbMuted)
                }
                .padding(.vertical, 4)
                .listRowBackground(Color.accentColor.opacity(0.12))
            }

            Section {
                ForEach(ordered) { group in
                    Button {
                        editingLimit = group
                    } label: {
                        BudgetEditRow(group: group, budgets: budgets)
                    }
                    .tint(.primary)
                    .deleteDisabled(false)
                }
                .onMove { from, to in
                    ordered.move(fromOffsets: from, toOffset: to)
                    BudgetOrder.save(ordered)
                }
                .onDelete { offsets in
                    deletingGroup = offsets.first.map { ordered[$0] }
                }
                Button {
                    showingGroupNew = true
                } label: {
                    Label("Add group", systemImage: "plus")
                        .font(.body.weight(.semibold))
                }
                .moveDisabled(true)
                .deleteDisabled(true)
            } header: {
                SectionLabel("Groups")
            } footer: {
                Text("Tap a group to change its limit. Set it per week, month or year; DebtsBook works out the rest.")
            }
            .dbCardRow()
        }
        .dbScreenBackground()
        .environment(\.editMode, .constant(.active))
        .navigationTitle("Budgets")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            ordered = BudgetOrder.sorted(groups)
        }
        .onChange(of: groups.map(\.persistentModelID)) {
            ordered = BudgetOrder.sorted(groups)
        }
        .sheet(item: $editingLimit) { group in
            GroupLimitSheet(group: group)
        }
        .sheet(isPresented: $showingGroupNew) {
            GroupNewView()
        }
        .confirmationModal(
            isPresented: Binding(get: { deletingGroup != nil }, set: { if !$0 { deletingGroup = nil } }),
            title: "Delete \(deletingGroup?.name ?? "group")?",
            message: "Its expenses stay, but won't be in a group anymore.",
            confirmLabel: "Delete",
            successMessage: "Group deleted",
            onConfirm: {
                if let deletingGroup {
                    deleteGroup(deletingGroup, budgets: budgets, expenses: expenses, in: modelContext)
                }
            }
        )
    }
}

private struct BudgetEditRow: View {
    let group: ExpenseGroup
    let budgets: [Budget]

    var body: some View {
        let rhythm = BudgetRhythm.get(for: group) ?? .week
        let limit = groupLimit(for: group, period: rhythm, budgets: budgets)
        HStack(spacing: DBMetrics.rowSpacing) {
            GroupIcon(group: group, size: 36)
            Text(group.name)
                .font(.body.weight(.medium))
                .lineLimit(1)
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                VStack(alignment: .trailing, spacing: 0) {
                    if let limit {
                        Text(limit, format: .currency(code: "NZD"))
                            .font(.dbAmount)
                            .dbNumberStyle()
                            .lineLimit(1)
                            .fixedSize()
                        Text("a \(rhythm.rawValue.lowercased())")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color.dbMuted)
                    } else {
                        Text("No limit")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Color.dbMuted)
                    }
                }
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.tint)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.dbBackground, in: RoundedRectangle(cornerRadius: DBMetrics.fieldRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: DBMetrics.fieldRadius, style: .continuous).strokeBorder(Color.dbSeparator))
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Edit limit")
    }
}

/// One group's limit as three linked fields: type a weekly, monthly or yearly amount and the others follow.
struct GroupLimitSheet: View {
    let group: ExpenseGroup

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query private var budgets: [Budget]
    @State private var text: [BudgetPeriod: String] = [:]
    @State private var typedIn: BudgetPeriod = .week
    @State private var noLimit = false
    @State private var loaded = false
    @FocusState private var focused: BudgetPeriod?

    private func parse(_ string: String) -> Decimal? {
        let cleaned = string.filter { $0.isNumber || $0 == "." || $0 == "," }.replacingOccurrences(of: ",", with: ".")
        return Decimal(string: cleaned)
    }

    private func format(_ amount: Decimal) -> String {
        amount.formatted(.number.precision(.fractionLength(2)).grouping(.never))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(BudgetPeriod.allCases, id: \.self) { period in
                        HStack {
                            Text("Per \(period.rawValue.lowercased())")
                                .font(.body.weight(.medium))
                            Spacer()
                            TextField("$0.00", text: binding(for: period))
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .font(.title3.weight(.heavy))
                                .dbNumberStyle()
                                .focused($focused, equals: period)
                                .frame(maxWidth: 170)
                                .accessibilityLabel("Limit per \(period.rawValue.lowercased())")
                        }
                        .disabled(noLimit)
                        .opacity(noLimit ? 0.4 : 1)
                    }
                } header: {
                    HStack(spacing: 10) {
                        GroupIcon(group: group, size: 32)
                        Text(group.name)
                            .font(.title3.weight(.heavy))
                            .foregroundStyle(Color.dbInk)
                    }
                    .textCase(nil)
                    .padding(.bottom, 6)
                } footer: {
                    Text("Type in any one. The others update.")
                }
                .dbCardRow()

                Section {
                    Toggle("No limit, just track spending", isOn: $noLimit)
                }
                .dbCardRow()
            }
            .dbScreenBackground()
            .navigationTitle("Limit")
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
                    .fontWeight(.semibold)
                }
            }
            .onAppear(perform: load)
        }
        .presentationDetents([.medium, .large])
    }

    private func binding(for period: BudgetPeriod) -> Binding<String> {
        Binding {
            text[period] ?? ""
        } set: { newValue in
            text[period] = newValue
            guard focused == period else { return }
            typedIn = period
            guard let amount = parse(newValue) else { return }
            for other in BudgetPeriod.allCases where other != period {
                text[other] = format(other.convert(amount, from: period))
            }
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        typedIn = BudgetRhythm.get(for: group) ?? .week
        let hasLimit = groupLimit(for: group, period: .week, budgets: budgets) != nil
        noLimit = !hasLimit
        for period in BudgetPeriod.allCases {
            if let amount = groupLimit(for: group, period: period, budgets: budgets) {
                text[period] = format(amount)
            }
        }
    }

    private func save() {
        if noLimit {
            setGroupLimit(nil, per: typedIn, for: group, budgets: budgets, in: modelContext)
        } else if let amount = text[typedIn].flatMap(parse), amount > 0 {
            setGroupLimit(amount, per: typedIn, for: group, budgets: budgets, in: modelContext)
        }
        dismiss()
    }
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
