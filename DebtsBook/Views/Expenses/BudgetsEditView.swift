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
                    Text("\(weeklyTotal.formatted(.currency(code: AppCurrency.code))) a week · \(BudgetPeriod.month.convert(weeklyTotal, from: .week).formatted(.currency(code: AppCurrency.code))) a month")
                        .font(.headline.weight(.heavy))
                        .dbNumberStyle()
                    Text("The sum of your budgets.")
                        .font(.caption)
                        .foregroundStyle(Color.dbMuted)
                }
                .padding(.vertical, 4)
                .listRowBackground(Color.dbAccent.opacity(0.12))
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
                    Label("Add budget", systemImage: "plus")
                        .font(.body.weight(.semibold))
                }
                .moveDisabled(true)
                .deleteDisabled(true)
            } header: {
                SectionLabel("Budgets")
            } footer: {
                Text("Tap a budget to change its limit. Set it per week, month or year; DebtsBook works out the rest.")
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
                .lineLimit(2)
                .layoutPriority(1)
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                if let limit {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(limit, format: .currency(code: AppCurrency.code).precision(.fractionLength(0...2)))
                            .font(.dbAmount)
                            .dbNumberStyle()
                        Text("/\(rhythm.shortName)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.dbMuted)
                    }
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
    @State private var editingStyle = false
    @State private var name = ""
    @State private var colorName: String?
    @State private var iconName: String?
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
                                .dbAmountField()
                                .frame(maxWidth: 170)
                                .focused($focused, equals: period)
                                .accessibilityLabel("Limit per \(period.rawValue.lowercased())")
                        }
                        .disabled(noLimit)
                        .opacity(noLimit ? 0.4 : 1)
                    }
                } header: {
                    HStack(spacing: 12) {
                        Button {
                            editingStyle = true
                        } label: {
                            GroupIcon(name: name.isEmpty ? group.name : name, iconName: iconName, color: GroupStyle.color(named: colorName) ?? .dbAccent, size: 44)
                                .overlay(alignment: .bottomTrailing) {
                                    Image(systemName: "pencil.circle.fill")
                                        .font(.body)
                                        .foregroundStyle(.white, Color.dbAccent)
                                        .offset(x: 6, y: 6)
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Change icon and colour")
                        TextField("Budget name", text: $name)
                            .font(.title3.weight(.heavy))
                            .foregroundStyle(Color.dbInk)
                            .submitLabel(.done)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 44)
                            .background(Color.dbBackground, in: RoundedRectangle(cornerRadius: DBMetrics.fieldRadius, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: DBMetrics.fieldRadius, style: .continuous).strokeBorder(Color.dbSeparator))
                    }
                    .textCase(nil)
                    .padding(.bottom, 8)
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
            .scrollDismissesKeyboard(.interactively)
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
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") {
                        focused = nil
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear(perform: load)
            .sheet(isPresented: $editingStyle) {
                NavigationStack {
                    Form {
                        GroupStyleSections(name: name, colorName: $colorName, iconName: $iconName)
                    }
                    .dbScreenBackground()
                    .navigationTitle("Icon and colour")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") {
                                editingStyle = false
                            }
                            .fontWeight(.semibold)
                        }
                    }
                }
            }
        }
        .presentationDetents([.fraction(0.75), .large])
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
        name = group.name
        colorName = group.colorName
        iconName = group.iconName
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
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty && trimmed != group.name {
            renameBudget(group, to: trimmed)
        }
        group.colorName = colorName
        group.iconName = iconName
        DataStore.commit(modelContext)
        if noLimit {
            setGroupLimit(nil, per: typedIn, for: group, budgets: budgets, in: modelContext)
        } else if let amount = text[typedIn].flatMap(parse), amount > 0 {
            setGroupLimit(amount, per: typedIn, for: group, budgets: budgets, in: modelContext)
        }
        dismiss()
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
