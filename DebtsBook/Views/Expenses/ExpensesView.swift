import SwiftUI
import SwiftData

/// Which expenses the All expenses list shows.
enum ExpenseFeedFilter: Hashable {
    case all
    case group(ExpenseGroup)
    case noGroup
}

enum ExpensesRoute: Hashable {
    case allExpenses(ExpenseFeedFilter)
    case insights
    case editBudgets
    case sharedBudget(UUID)
}

/// The Expenses tab: money left in the chosen period, things to review, the way into every expense,
/// and each budget. Budgets first, because "how much can I still spend?" is what people open it for.
struct ExpensesView: View {

    @Binding var showingActivity: Bool
    @State private var path: [ExpensesRoute] = []
    @Environment(\.tabReselectCount) private var tabReselectCount
    @State private var range: BudgetPeriod = .week
    @State private var offset = 0
    @State private var showingPeriodPicker = false
    @State private var showingReview = false
    @State private var showingGroupNew = false
    @State private var showingSetup = false
    @Query(sort: \Expense.date, order: .reverse) private var expenses: [Expense]
    @Query private var budgets: [Budget]
    @Query(sort: \ExpenseGroup.name) private var groups: [ExpenseGroup]
    @Query private var pendingExpenses: [PendingExpense]
    @Query private var friends: [Friend]
    @State private var showingSharedNew = false
    private var sharedBudgets = SharedBudgetService.shared

    // Written out: the private property above makes the synthesized init private, which older
    // Xcode versions (CI) don't let #Preview use.
    init(showingActivity: Binding<Bool>) {
        _showingActivity = showingActivity
    }

    private var overview: BudgetOverview {
        budgetOverview(expenses: expenses, budgets: budgets, groups: BudgetOrder.sorted(groups), period: range, offset: offset)
    }

    private var reviewCount: Int {
        pendingExpenses.count + expenses.filter(\.needsCategorizing).count
    }

    private var spendingDates: [Date] {
        expenses.filter(\.countsAsSpending).map(\.date)
    }

    var body: some View {
        let overview = overview
        NavigationStack(path: $path) {
            List {
                Section {
                    Button {
                        if overview.hasLimits || overview.totalLimit != nil {
                            path.append(.insights)
                        } else {
                            showingSetup = true
                        }
                    } label: {
                        BudgetSummaryCard(overview: overview)
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .accessibilityIdentifier("budgetSummaryCard")

                    if reviewCount > 0 {
                        Button {
                            showingReview = true
                        } label: {
                            ReviewBanner(count: reviewCount)
                        }
                        .buttonStyle(.plain)
                        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 0, trailing: 0))
                        .listRowBackground(Color.clear)
                        .accessibilityIdentifier("reviewBanner")
                    }
                }
                .listRowSeparator(.hidden)

                if !expenses.isEmpty {
                    Section {
                        NavigationLink(value: ExpensesRoute.allExpenses(.all)) {
                            HStack {
                                Label("All expenses", systemImage: "list.bullet.rectangle")
                                    .font(.body.weight(.semibold))
                                Spacer()
                                Text("\(expenses.filter { overview.interval.contains($0.date) }.count)")
                                    .foregroundStyle(Color.dbMuted)
                            }
                        }
                        .accessibilityIdentifier("allExpensesLink")
                        .dbCardRow()
                    }
                }

                Section {
                    ForEach(overview.groups) { status in
                        NavigationLink(value: ExpensesRoute.allExpenses(.group(status.group))) {
                            BudgetStatusRow(status: status, isPast: overview.isPast)
                        }
                        .dbCardRow()
                    }
                    if overview.ungroupedSpent > 0 {
                        NavigationLink(value: ExpensesRoute.allExpenses(.noGroup)) {
                            UngroupedRow(spent: overview.ungroupedSpent)
                        }
                        .dbCardRow()
                    }
                    Button {
                        showingGroupNew = true
                    } label: {
                        Label("Add budget", systemImage: "plus")
                            .font(.body.weight(.semibold))
                    }
                    .dbCardRow()
                } header: {
                    HStack {
                        SectionLabel("Budgets")
                        Spacer()
                        if !groups.isEmpty {
                            Button("Edit", systemImage: "pencil") {
                                path.append(.editBudgets)
                            }
                            .labelStyle(.titleAndIcon)
                            .font(.body.weight(.semibold))
                            .textCase(nil)
                        }
                    }
                }

                if AuthService.shared.isSignedIn && friends.contains(where: { $0.linkedUserID != nil }) {
                    sharedSection
                }
            }
            .dbScreenBackground()
            .listSectionSpacing(.compact)
            .navigationTitle("Expenses")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    PeriodControl(range: range, offset: $offset, canGoBack: canGoBack(overview)) {
                        showingPeriodPicker = true
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingActivity = true
                    } label: {
                        Image(systemName: "clock.arrow.circlepath")
                    }
                    .accessibilityLabel("Activity")
                }
            }
            .navigationDestination(for: ExpensesRoute.self) { route in
                switch route {
                case .allExpenses(let filter):
                    AllExpensesView(initialFilter: filter, period: range)
                case .insights:
                    InsightsView(range: range, offset: offset)
                case .editBudgets:
                    BudgetsEditView()
                case .sharedBudget(let id):
                    SharedBudgetDetailView(budgetID: id)
                }
            }
            .navigationDestination(isPresented: $showingActivity) {
                ActivityView()
            }
            .onChange(of: tabReselectCount) {
                path.removeAll()
            }
            .sheet(isPresented: $showingPeriodPicker) {
                PeriodPicker(range: range, selected: overview.interval, spendingDates: spendingDates, allowsRangeChange: true, availableFrom: expenses.last?.date) { chosenRange, date in
                    range = chosenRange
                    offset = chosenRange.offset(of: date)
                }
            }
            .sheet(isPresented: $showingSharedNew) {
                SharedBudgetEditSheet()
            }
            .sheet(isPresented: $showingReview) {
                ReviewSheet()
            }
            .sheet(isPresented: $showingGroupNew) {
                GroupNewView()
            }
            .sheet(isPresented: $showingSetup) {
                BudgetSetupView()
            }
        }
    }

    /// Budgets shared with connected friends. Separate from the total above: your share of those
    /// expenses already counts in your own budgets.
    private var sharedSection: some View {
        Section {
            ForEach(sharedBudgets.budgets) { budget in
                if let friend = friends.first(where: { $0.connectionID == budget.connectionID && $0.linkedUserID != nil }) {
                    NavigationLink(value: ExpensesRoute.sharedBudget(budget.id)) {
                        SharedBudgetRow(budget: budget, friend: friend, status: budget.status(in: expenses))
                    }
                    .dbCardRow()
                }
            }
            Button {
                showingSharedNew = true
            } label: {
                Label("Share a budget with a friend", systemImage: "person.2.fill")
                    .font(.body.weight(.semibold))
            }
            .dbCardRow()
        } header: {
            SectionLabel("Shared with friends")
        } footer: {
            Text("Plan spending together, like groceries or a trip. Shared budgets don't change your total above.")
        }
    }

    private func canGoBack(_ overview: BudgetOverview) -> Bool {
        guard let oldest = expenses.last?.date else { return false }
        return oldest < overview.interval.start
    }
}

/// ‹ This week ▾ › : arrows step between periods, the title opens the picker (Week / Month / Year).
private struct PeriodControl: View {
    let range: BudgetPeriod
    @Binding var offset: Int
    let canGoBack: Bool
    let onPick: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button {
                offset -= 1
            } label: {
                Image(systemName: "chevron.left")
            }
            .disabled(!canGoBack)
            .accessibilityLabel("Previous \(range.rawValue)")

            Button(action: onPick) {
                Text(periodTitle(range: range, offset: offset))
                .contentTransition(.numericText())
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Color.dbInk)
                .padding(.horizontal, 6)
            }
            .accessibilityIdentifier("periodButton")

            Button {
                offset += 1
            } label: {
                Image(systemName: "chevron.right")
            }
            .disabled(offset >= 0)
            .accessibilityLabel("Next \(range.rawValue)")
        }
        .animation(.default, value: offset)
    }
}

/// "This week", "Last month", or the period's dates further back.
func periodTitle(range: BudgetPeriod, offset: Int) -> String {
    let unit = range.rawValue.lowercased()
    switch offset {
    case 0:
        return "This \(unit)"
    case -1:
        return "Last \(unit)"
    default:
        return range.label(for: range.dateInterval(offset: offset))
    }
}

/// The brand card: money left (or the final result for a past period), spent of total, and a bar with
/// a marker for where spending should be by now.
struct BudgetSummaryCard: View {
    let overview: BudgetOverview

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(label)
                    .font(.subheadline)
                    .opacity(0.85)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.subheadline.weight(.bold))
                    .opacity(0.8)
            }
            if let limit = overview.totalLimit, let left = overview.totalLeft {
                Text(bigText(left: left))
                    .font(.dbHeroNumber)
                    .dbNumberStyle()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .contentTransition(.numericText())
                Text("\(overview.totalSpent.formatted(.currency(code: AppCurrency.code))) spent of \(limit.formatted(.currency(code: AppCurrency.code)))")
                    .font(.subheadline)
                    .opacity(0.92)
                progress(limit: limit)
                    .padding(.top, 6)
            } else {
                Text(overview.totalSpent, format: .currency(code: AppCurrency.code))
                    .font(.dbHeroNumber)
                    .dbNumberStyle()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Label("Create your budget", systemImage: "plus")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    // A rounded rectangle, not a capsule: at large text sizes the label wraps.
                    .background(.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .foregroundStyle(Color.dbBrand)
                    .padding(.top, 4)
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DBMetrics.cardPadding)
        .background(overview.isPast ? Color.dbBrandDeep : Color.dbBrand, in: RoundedRectangle(cornerRadius: DBMetrics.cardRadius, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityHint(overview.totalLimit == nil ? "Create your budget" : "Shows insights")
    }

    private var label: String {
        let period = periodTitle(range: overview.period, offset: overview.offset)
        if overview.totalLimit == nil {
            return "Spent \(period.lowercased())"
        }
        if overview.isPast {
            return "\(period) · final result"
        }
        return "Left \(period.lowercased())"
    }

    private func bigText(left: Decimal) -> String {
        let amount = abs(left).formatted(.currency(code: AppCurrency.code))
        if left < 0 {
            return "\(amount) over"
        }
        if overview.isPast {
            return "\(amount) under"
        }
        return amount
    }

    private func progress(limit: Decimal) -> some View {
        let used = limit > 0 ? min(Double(truncating: (overview.totalSpent / limit) as NSDecimalNumber), 1) : 0
        return GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.25))
                Capsule().fill(cardBarColor(used: used)).frame(width: proxy.size.width * used)
                if overview.isCurrent {
                    // Where spending would be if it were spread evenly over the period.
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(Color.dbBrandDeep)
                        .frame(width: 3, height: 16)
                        .offset(x: proxy.size.width * overview.elapsed - 1.5)
                }
            }
        }
        .frame(height: 8)
    }

    private func cardBarColor(used: Double) -> Color {
        if used >= 0.95 {
            return .dbNegative
        }
        if used >= 0.8 {
            return .yellow
        }
        return .white
    }
}

private struct ReviewBanner: View {
    let count: Int

    var body: some View {
        HStack {
            Label(count == 1 ? "1 to review" : "\(count) to review", systemImage: "tray.full")
            Spacer()
            Image(systemName: "chevron.right")
        }
        .font(.subheadline.weight(.semibold))
        // Orange like the pending badges: something is waiting on you.
        .foregroundStyle(.orange)
        .padding(.horizontal, 14)
        .frame(minHeight: 44)
        .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

/// Pending card payments and shared expenses waiting for a group.
private struct ReviewSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var loggingPending: PendingExpense?

    var body: some View {
        NavigationStack {
            List {
                ExpenseInboxSections(loggingPending: $loggingPending)
            }
            .dbScreenBackground()
            .navigationTitle("To review")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
            .overlay {
                ReviewEmptyState()
            }
            .sheet(item: $loggingPending) { pending in
                ExpenseNewView(pending: pending)
            }
        }
    }
}

private struct ReviewEmptyState: View {
    @Query private var pendingExpenses: [PendingExpense]
    @Query private var expenses: [Expense]

    var body: some View {
        if pendingExpenses.isEmpty && !expenses.contains(where: \.needsCategorizing) {
            ContentUnavailableView("All done", systemImage: "checkmark.circle", description: Text("Nothing left to review."))
        }
    }
}

struct BudgetStatusRow: View {
    let status: GroupBudgetStatus
    /// Past periods read "under" instead of "left".
    var isPast = false

    var body: some View {
        HStack(spacing: DBMetrics.rowSpacing) {
            GroupIcon(group: status.group, size: 36)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(status.group.name)
                        .font(.body.weight(.medium))
                        .lineLimit(2)
                    Spacer(minLength: 8)
                    if let left = status.left {
                        Text(leftText(left))
                            .font(.dbAmount)
                            .dbNumberStyle()
                            .foregroundStyle(left < 0 ? Color.dbNegative : Color.dbInk)
                            .fixedSize()
                    }
                }
                if let limit = status.limit {
                    ProgressView(value: min(status.fractionUsed, 1))
                        .tint(barColor)
                    Text("\(status.spent.formatted(.currency(code: AppCurrency.code))) spent of \(limit.formatted(.currency(code: AppCurrency.code)))\(status.usesOwnRhythm ? " this \(status.period.rawValue.lowercased())" : "")")
                        .font(.caption)
                        .foregroundStyle(Color.dbMuted)
                } else {
                    Text("No limit · \(status.spent.formatted(.currency(code: AppCurrency.code))) spent")
                        .font(.caption)
                        .foregroundStyle(Color.dbMuted)
                }
            }
        }
        .padding(.vertical, 2)
    }

    private func leftText(_ left: Decimal) -> String {
        let amount = abs(left).formatted(.currency(code: AppCurrency.code))
        if left < 0 {
            return "\(amount) over"
        }
        if isPast {
            return "\(amount) under"
        }
        return "\(amount) left"
    }

    private var barColor: Color {
        if status.isOver || status.fractionUsed >= 0.95 {
            return .dbNegative
        }
        if status.fractionUsed >= 0.8 {
            return .yellow
        }
        return .dbAccent
    }
}

private struct UngroupedRow: View {
    let spent: Decimal

    var body: some View {
        HStack(spacing: DBMetrics.rowSpacing) {
            GroupIcon(name: PeriodSpending.noGroupName, iconName: "tray.fill", color: .gray, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(PeriodSpending.noGroupName)
                    .font(.body.weight(.medium))
                Text("Not in a budget · \(spent.formatted(.currency(code: AppCurrency.code))) spent")
                    .font(.caption)
                    .foregroundStyle(Color.dbMuted)
            }
        }
        .padding(.vertical, 2)
    }
}

/// Budget order chosen in Edit budgets. Device-only, so no schema or sync change.
enum BudgetOrder {
    private static let key = "budgetOrder"

    static func groupKey(_ group: ExpenseGroup) -> String {
        group.remoteID?.uuidString ?? group.name
    }

    static func sorted(_ groups: [ExpenseGroup], defaults: UserDefaults = .standard) -> [ExpenseGroup] {
        let order = defaults.stringArray(forKey: key) ?? []
        return groups.sorted { lhs, rhs in
            let left = order.firstIndex(of: groupKey(lhs)) ?? Int.max
            let right = order.firstIndex(of: groupKey(rhs)) ?? Int.max
            if left != right {
                return left < right
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    static func renameKey(from oldKey: String, to newKey: String, defaults: UserDefaults = .standard) {
        guard oldKey != newKey, var order = defaults.stringArray(forKey: key), let index = order.firstIndex(of: oldKey) else { return }
        order[index] = newKey
        defaults.set(order, forKey: key)
    }

    static func save(_ groups: [ExpenseGroup], defaults: UserDefaults = .standard) {
        defaults.set(groups.map(groupKey), forKey: key)
    }
}

#Preview {
    ExpensesView(showingActivity: .constant(false))
        .modelContainer(PreviewSampleData.container)
}
