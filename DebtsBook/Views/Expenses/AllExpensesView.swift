import SwiftUI
import SwiftData

/// Every expense, all time, newest first: search, filter by budget, grouped by day, week or month.
/// Opened from "All expenses" or a budget row (already filtered to that budget).
struct AllExpensesView: View {

    enum Grouping: String, CaseIterable {
        case day = "By day"
        case week = "By week"
        case month = "By month"
    }

    /// The period the Expenses tab is showing, used for a budget's "left" header.
    let period: BudgetPeriod
    @State private var filter: ExpenseFeedFilter
    @State private var grouping: Grouping = .day
    @State private var searchText = ""
    @State private var viewingExpense: Expense?
    @State private var editingBudget: ExpenseGroup?
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Expense.date, order: .reverse) private var expenses: [Expense]
    @Query(sort: \ExpenseGroup.name) private var groups: [ExpenseGroup]
    @Query private var budgets: [Budget]

    init(initialFilter: ExpenseFeedFilter, period: BudgetPeriod) {
        self.period = period
        _filter = State(initialValue: initialFilter)
    }

    private var filtered: [Expense] {
        let query = searchText.trimmingCharacters(in: .whitespaces)
        return expenses.filter { expense in
            guard matchesFilter(expense) else { return false }
            guard !query.isEmpty else { return true }
            return expense.title.localizedCaseInsensitiveContains(query)
                || (expense.friend?.name.localizedCaseInsensitiveContains(query) ?? false)
                || (expense.group?.name.localizedCaseInsensitiveContains(query) ?? false)
                || (expense.comment?.localizedCaseInsensitiveContains(query) ?? false)
        }
    }

    private func matchesFilter(_ expense: Expense) -> Bool {
        switch filter {
        case .all:
            return true
        case .group(let group):
            return expense.group?.persistentModelID == group.persistentModelID
        case .noGroup:
            return expense.group == nil && expense.isPersonal
        }
    }

    private func sections(of filtered: [Expense]) -> [(title: String, total: Decimal, expenses: [Expense])] {
        let calendar = Calendar.current
        let component: Calendar.Component
        switch grouping {
        case .day: component = .day
        case .week: component = .weekOfYear
        case .month: component = .month
        }
        var result: [(title: String, total: Decimal, expenses: [Expense])] = []
        var currentStart: Date?
        for expense in filtered {
            let start = calendar.dateInterval(of: component, for: expense.date)?.start ?? expense.date
            if start != currentStart {
                result.append((sectionTitle(start: start), 0, []))
                currentStart = start
            }
            result[result.count - 1].expenses.append(expense)
            result[result.count - 1].total += expense.loggedAmount
        }
        return result
    }

    private func sectionTitle(start: Date) -> String {
        let calendar = Calendar.current
        switch grouping {
        case .day:
            if calendar.isDateInToday(start) {
                return "Today"
            }
            if calendar.isDateInYesterday(start) {
                return "Yesterday"
            }
            // Other years get the year, so 15 Dec 2025 isn't mistaken for this 15 Dec.
            if calendar.isDate(start, equalTo: Date(), toGranularity: .year) {
                return start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
            }
            return start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year())
        case .week:
            let label = BudgetPeriod.week.label(for: BudgetPeriod.week.dateInterval(containing: start))
            if calendar.isDate(start, equalTo: Date(), toGranularity: .year) {
                return label
            }
            return "\(label) \(start.formatted(.dateTime.year()))"
        case .month:
            return start.formatted(.dateTime.month(.wide).year())
        }
    }

    private var filteredGroup: ExpenseGroup? {
        if case .group(let group) = filter {
            return group
        }
        return nil
    }

    private var emptyTitle: String {
        switch filter {
        case .all: return "No expenses yet."
        case .group(let group): return "No \(group.name) expenses yet."
        case .noGroup: return "No expenses without a budget."
        }
    }

    private var title: String {
        switch filter {
        case .all: return "All expenses"
        case .group(let group): return group.name
        case .noGroup: return PeriodSpending.noGroupName
        }
    }

    var body: some View {
        // Filtered once per redraw (search reruns it on every letter).
        let filtered = filtered
        List {
            Section {
                filterChips
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                if !filtered.isEmpty {
                Picker("Group by", selection: $grouping) {
                    ForEach(Grouping.allCases, id: \.self) { option in
                        Text(option.rawValue).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                .listRowBackground(Color.clear)
                }
            }
            .listRowSeparator(.hidden)

            if case .group(let group) = filter, !group.isDeleted {
                Section {
                    if let status = fixedBudgetStatus(for: group, expenses: expenses) {
                        FixedBudgetRow(status: status)
                    } else if let status = currentStatus(for: group), status.limit != nil {
                        BudgetStatusRow(status: status)
                    }
                    Button("Edit budget", systemImage: "pencil") {
                        editingBudget = group
                    }
                } header: {
                    SectionLabel(group.isFixedBudget ? "Fixed budget" : periodTitle(range: period, offset: 0))
                }
                .dbCardRow()
            }

            if filtered.isEmpty && searchText.isEmpty {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(emptyTitle)
                            .font(.body.weight(.semibold))
                        Text("Tap + to add one.")
                            .font(.subheadline)
                            .foregroundStyle(Color.dbMuted)
                    }
                    .padding(.vertical, 6)
                }
                .dbCardRow()
            }

            ForEach(sections(of: filtered), id: \.title) { section in
                Section {
                    ForEach(section.expenses) { expense in
                        Button {
                            viewingExpense = expense
                        } label: {
                            ExpenseRow(expense: expense, showsDate: grouping != .day)
                        }
                        .tint(.primary)
                        .settleSwipeAction(for: expense, in: modelContext)
                    }
                } header: {
                    HStack {
                        SectionLabel(section.title)
                        Spacer()
                        Text(section.total, format: .currency(code: AppCurrency.code))
                            .font(.dbSectionLabel)
                            .dbNumberStyle()
                            .foregroundStyle(Color.dbMuted)
                    }
                }
                .dbCardRow()
            }
        }
        .dbScreenBackground()
        .overlay {
            if filtered.isEmpty && !searchText.isEmpty {
                ContentUnavailableView.search(text: searchText)
            }
        }
        .searchable(text: $searchText, prompt: "Search expenses")
        .addExpensePicksGroup(filteredGroup)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $viewingExpense) { expense in
            ExpenseDetailView(expense: expense)
        }
        .sheet(item: $editingBudget) { group in
            BudgetEditorSheet(target: .personal(group)) { deleted in
                // Its page has nothing left to show once the budget is gone.
                if deleted {
                    filter = .all
                    dismiss()
                }
            }
        }
    }

    private func currentStatus(for group: ExpenseGroup) -> GroupBudgetStatus? {
        budgetOverview(expenses: expenses, budgets: budgets, groups: [group], period: period, offset: 0)
            .groups.first
    }

    private var filterChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip("All", icon: nil, isOn: filter == .all) { filter = .all }
                ForEach(BudgetOrder.sorted(groups)) { group in
                    chip(group.name, icon: AnyView(GroupIcon(group: group, size: 22)), isOn: filter == .group(group)) { filter = .group(group) }
                }
                chip(PeriodSpending.noGroupName, icon: AnyView(GroupIcon(name: PeriodSpending.noGroupName, iconName: "tray.fill", color: .gray, size: 22)), isOn: filter == .noGroup) { filter = .noGroup }
            }
            .padding(.vertical, 2)
        }
    }

    private func chip(_ title: String, icon: AnyView?, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon {
                    icon
                }
                Text(title)
            }
                .font(.subheadline.weight(.semibold))
                .padding(.leading, icon == nil ? 14 : 7)
                .padding(.trailing, 14)
                .frame(minHeight: 36)
                .foregroundStyle(isOn ? Color.dbBackground : Color.dbInk)
                .background(isOn ? Color.dbInk : Color.dbSurface, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? [.isSelected] : [])
    }
}

#Preview {
    NavigationStack {
        AllExpensesView(initialFilter: .all, period: .week)
    }
    .modelContainer(PreviewSampleData.container)
}
