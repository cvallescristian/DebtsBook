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
    /// Within a budget: one label, "No label" (.none), or all of them (nil).
    @State private var labelFilter: LabelFilter?
    @State private var addingLabelTo: ExpenseGroup?
    @State private var editingLabel: BudgetLabel?
    @State private var catchUp: CatchUpBatch?
    /// Budgets whose "Split it with labels" invitation was dismissed (device-only).
    @AppStorage("labelNudgeDismissed") private var nudgeDismissedRaw = ""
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
            guard expense.group?.persistentModelID == group.persistentModelID else { return false }
            switch labelFilter {
            case nil: return true
            case .noLabel: return expense.label == nil
            case .label(let id): return expense.label?.persistentModelID == id
            }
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
                if let group = filteredGroup, !group.sortedLabels.isEmpty {
                    labelChips(for: group)
                        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 4, trailing: 0))
                        .listRowBackground(Color.clear)
                }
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
                let shares = labelBreakdown(expenses, group: group, in: labelInterval(for: group))
                Section {
                    if let status = fixedBudgetStatus(for: group, expenses: expenses) {
                        FixedBudgetRow(status: status)
                    } else if let status = currentStatus(for: group), status.limit != nil {
                        BudgetStatusRow(status: status)
                    }
                    if !group.sortedLabels.isEmpty {
                        LabelBreakdownView(shares: shares, selected: labelFilter, budgetName: group.name) { picked in
                            labelFilter = picked
                        }
                    }
                    Button(group.sortedLabels.isEmpty ? "Edit budget" : "Edit budget and labels", systemImage: "pencil") {
                        editingBudget = group
                    }
                    if group.sortedLabels.isEmpty && !isNudgeDismissed(group) {
                        labelNudge(for: group)
                    }
                } header: {
                    SectionLabel(group.isFixedBudget ? "Fixed budget" : periodTitle(range: period, offset: 0))
                }
                .dbCardRow()

                if !group.sortedLabels.isEmpty, let unlabelled = shares.first(where: { $0.label == nil }), unlabelled.count > 0, labelFilter == nil {
                    Section {
                        Button {
                            catchUp = CatchUpBatch(group: group, expenses: unlabelledExpenses(in: group))
                        } label: {
                            HStack {
                                Text(unlabelled.count == 1 ? "1 expense without a label" : "\(unlabelled.count) expenses without a label")
                                Spacer()
                                Text("Label them")
                                Image(systemName: "chevron.right")
                            }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.orange)
                        }
                        .accessibilityIdentifier("labelThem")
                    }
                    .listRowBackground(Color.orange.opacity(0.14))
                }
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
        .sheet(item: $addingLabelTo) { group in
            LabelEditorSheet(group: group)
        }
        .sheet(item: $catchUp) { batch in
            LabelCatchUpView(group: batch.group, expenses: batch.expenses)
        }
        .onChange(of: filter) {
            labelFilter = nil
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

    /// The stretch the label split covers: the whole budget for a fixed one, otherwise the
    /// period its card shows (its own rhythm when it has one).
    private func labelInterval(for group: ExpenseGroup) -> DateInterval? {
        if group.isFixedBudget {
            return nil
        }
        if let status = currentStatus(for: group), status.limit != nil {
            return status.period.dateInterval(containing: Date())
        }
        return period.dateInterval(offset: 0, from: Date())
    }

    private func unlabelledExpenses(in group: ExpenseGroup) -> [Expense] {
        let interval = labelInterval(for: group)
        return expenses.filter {
            $0.group?.persistentModelID == group.persistentModelID && $0.label == nil
                && $0.countsAsSpending && (interval?.contains($0.date) ?? true)
        }
    }

    private func isNudgeDismissed(_ group: ExpenseGroup) -> Bool {
        nudgeDismissedRaw.split(separator: ",").contains(Substring(group.name))
    }

    private func labelNudge(for group: ExpenseGroup) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Split it with labels")
                    .font(.subheadline.weight(.semibold))
                Text("See what you spend on each part, e.g. Clothes or Fun.")
                    .font(.caption)
                    .foregroundStyle(Color.dbMuted)
            }
            Spacer(minLength: 8)
            Button("Add", systemImage: "plus") {
                addingLabelTo = group
            }
            .font(.subheadline.weight(.semibold))
            .buttonStyle(.borderless)
            .accessibilityIdentifier("labelNudgeAdd")
            Button("Dismiss", systemImage: "xmark") {
                let names = nudgeDismissedRaw.split(separator: ",").map(String.init) + [group.name]
                nudgeDismissedRaw = names.joined(separator: ",")
            }
            .labelStyle(.iconOnly)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Color.dbMuted)
            .buttonStyle(.borderless)
            .frame(minWidth: 44, minHeight: 44)
        }
    }

    private func labelChips(for group: ExpenseGroup) -> some View {
        let hasUnlabelled = expenses.contains { $0.group?.persistentModelID == group.persistentModelID && $0.label == nil }
        let selectedID: AnyHashable? = {
            switch labelFilter {
            case nil: return AnyHashable("allLabels")
            case .noLabel: return AnyHashable("noLabel")
            case .label(let id): return AnyHashable(id)
            }
        }()
        return SelectedChipScroller(selectedID: selectedID) {
            LabelChip(title: "All labels", isOn: labelFilter == nil) { labelFilter = nil }
                .id(AnyHashable("allLabels"))
            ForEach(group.sortedLabels) { label in
                let isOn = labelFilter == .label(label.persistentModelID)
                LabelChip(title: label.name, color: label.color, isOn: isOn) {
                    labelFilter = isOn ? nil : .label(label.persistentModelID)
                }
                .id(AnyHashable(label.persistentModelID))
                .contextMenu {
                    Button("Edit Label", systemImage: "pencil") { editingLabel = label }
                }
            }
            if hasUnlabelled {
                LabelChip(title: "No label", color: .gray, isOn: labelFilter == .noLabel) {
                    labelFilter = labelFilter == .noLabel ? nil : .noLabel
                }
                .id(AnyHashable("noLabel"))
            }
            LabelChip(title: "Label", isAdd: true) { addingLabelTo = group }
        }
        .sheet(item: $editingLabel) { label in
            if let group = label.group {
                LabelEditorSheet(group: group, label: label)
            }
        }
    }

    private func currentStatus(for group: ExpenseGroup) -> GroupBudgetStatus? {
        budgetOverview(expenses: expenses, budgets: budgets, groups: [group], period: period, offset: 0)
            .groups.first
    }

    private var filterChips: some View {
        let selectedID: AnyHashable = {
            switch filter {
            case .all: return AnyHashable("all")
            case .group(let group): return AnyHashable(group.persistentModelID)
            case .noGroup: return AnyHashable("noGroup")
            }
        }()
        return SelectedChipScroller(selectedID: selectedID) {
            chip("All", icon: nil, isOn: filter == .all) { filter = .all }
                .id(AnyHashable("all"))
            ForEach(BudgetOrder.sorted(groups)) { group in
                chip(group.name, icon: AnyView(GroupIcon(group: group, size: 22)), isOn: filter == .group(group)) { filter = .group(group) }
                    .id(AnyHashable(group.persistentModelID))
            }
            chip(PeriodSpending.noGroupName, icon: AnyView(GroupIcon(name: PeriodSpending.noGroupName, iconName: "tray.fill", color: .gray, size: 22)), isOn: filter == .noGroup) { filter = .noGroup }
                .id(AnyHashable("noGroup"))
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

/// Which of a budget's expenses the list shows, besides "all of them".
enum LabelFilter: Hashable {
    case label(PersistentIdentifier)
    case noLabel
}

/// Expenses handed to the catch-up flow, fixed when it opens so labelling one doesn't reshuffle the rest.
struct CatchUpBatch: Identifiable {
    let id = UUID()
    let group: ExpenseGroup
    let expenses: [Expense]
}

/// The split of a budget across its labels: a coloured bar, then one row per label. Tapping a
/// row filters the list to it; with a label picked, only that label's share shows.
struct LabelBreakdownView: View {
    let shares: [LabelShare]
    let selected: LabelFilter?
    let budgetName: String
    let pick: (LabelFilter?) -> Void

    private var total: Decimal { shares.reduce(Decimal(0)) { $0 + $1.spent } }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            bar
            if let share = selectedShare {
                Text(summary(of: share))
                    .font(.footnote)
                    .foregroundStyle(Color.dbMuted)
            } else {
                VStack(spacing: 0) {
                    ForEach(shares) { share in
                        Button {
                            pick(share.label.map { .label($0.persistentModelID) } ?? .noLabel)
                        } label: {
                            row(share)
                        }
                        .buttonStyle(.plain)
                        if share.id != shares.last?.id {
                            Divider()
                        }
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private var selectedShare: LabelShare? {
        switch selected {
        case nil: return nil
        case .noLabel: return shares.first { $0.label == nil }
        case .label(let id): return shares.first { $0.label?.persistentModelID == id }
        }
    }

    private func color(of share: LabelShare) -> Color {
        share.label?.color ?? Color.dbMuted.opacity(0.5)
    }

    private var bar: some View {
        GeometryReader { proxy in
            HStack(spacing: 2) {
                ForEach(shares) { share in
                    let fraction = labelFraction(share, of: shares)
                    if fraction > 0 {
                        let dimmed = selectedShare != nil && selectedShare?.id != share.id
                        Capsule()
                            .fill(dimmed ? Color.dbSeparator : color(of: share))
                            .frame(width: max(proxy.size.width * fraction - 2, 3))
                    }
                }
                if total == 0 {
                    Capsule().fill(Color.dbSeparator)
                }
            }
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }

    private func row(_ share: LabelShare) -> some View {
        HStack(spacing: 10) {
            Circle()
                .fill(color(of: share))
                .frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 1) {
                Text(share.label?.name ?? "No label")
                    .font(.subheadline)
                Text(share.count == 1 ? "1 expense" : "\(share.count) expenses")
                    .font(.caption)
                    .foregroundStyle(Color.dbMuted)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 1) {
                Text(share.spent, format: .currency(code: AppCurrency.code))
                    .font(.subheadline.weight(.semibold))
                    .dbNumberStyle()
                if total > 0 {
                    Text(labelFraction(share, of: shares), format: .percent.precision(.fractionLength(0)))
                        .font(.caption)
                        .foregroundStyle(Color.dbMuted)
                }
            }
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Shows only these expenses")
    }

    private func summary(of share: LabelShare) -> String {
        let amount = share.spent.formatted(.currency(code: AppCurrency.code))
        let name = share.label?.name ?? "No label"
        let count = share.count == 1 ? "1 expense" : "\(share.count) expenses"
        guard total > 0 else { return "\(name): \(amount) · \(count)" }
        let percent = labelFraction(share, of: shares).formatted(.percent.precision(.fractionLength(0)))
        return "\(name): \(amount), \(percent) of \(total.formatted(.currency(code: AppCurrency.code))) spent in \(budgetName) · \(count)"
    }
}
