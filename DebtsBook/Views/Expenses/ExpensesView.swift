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
    @State private var router = NotificationRouter.shared
    @State private var showingNewBudget = false
    @State private var showingSetup = false
    @Query(sort: \Expense.date, order: .reverse) private var expenses: [Expense]
    @Query private var budgets: [Budget]
    @Query(sort: \ExpenseGroup.name) private var groups: [ExpenseGroup]
    @Query private var pendingExpenses: [PendingExpense]
    @Environment(\.modelContext) private var modelContext

    // Written out: older Xcode versions (CI) don't let #Preview use a synthesized private init.
    init(showingActivity: Binding<Bool>) {
        _showingActivity = showingActivity
    }

    private var overview: BudgetOverview {
        budgetOverview(expenses: expenses, budgets: budgets, groups: BudgetOrder.sorted(groups), period: range, offset: offset)
    }

    private var fixedStatuses: [FixedBudgetStatus] {
        BudgetOrder.sorted(groups).compactMap { fixedBudgetStatus(for: $0, expenses: expenses) }
    }

    private var reviewCount: Int {
        pendingExpenses.count + expenses.filter(\.needsCategorizing).count
    }

    /// Auto-logged in the last few days: To review lists them with Undo.
    private var autoLoggedCount: Int {
        AutoLog.recent(expenses).count
    }

    private var spendingDates: [Date] {
        expenses.filter(\.countsAsSpending).map(\.date)
    }

    var body: some View {
        // Worked out once per redraw and passed down: each one reads every expense.
        let overview = overview
        let fixedStatuses = fixedStatuses
        let budgetSections = budgetSections(overview, fixedStatuses: fixedStatuses)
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
                        BudgetSummaryCard(overview: overview, fixedSpent: fixedBudgetSpending(expenses, in: overview.interval))
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .accessibilityIdentifier("budgetSummaryCard")

                    if reviewCount > 0 || autoLoggedCount > 0 {
                        Button {
                            showingReview = true
                        } label: {
                            ReviewBanner(count: reviewCount, autoLogged: autoLoggedCount)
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
                                Text(allExpensesCount(overview))
                                    .foregroundStyle(Color.dbMuted)
                            }
                        }
                        .accessibilityIdentifier("allExpensesLink")
                        .dbCardRow()
                    }
                }

                ForEach(budgetSections, id: \.self) { section in
                    switch section {
                    case .repeating: repeatingSection(overview, showsEdit: section == budgetSections.first)
                    case .limited: limitedSection(fixedStatuses, showsEdit: section == budgetSections.first)
                    case .noLimit: noLimitSection(overview, showsEdit: section == budgetSections.first)
                    case .noBudget: noBudgetSection(overview, showsEdit: section == budgetSections.first)
                    }
                }

                Section {
                    Button {
                        showingNewBudget = true
                    } label: {
                        Label("Add budget", systemImage: "plus")
                            .font(.body.weight(.semibold))
                    }
                    .accessibilityIdentifier("addBudget")
                    .dbCardRow()
                } footer: {
                    if budgetSections.contains(.limited) {
                        Text("Limited budgets aren't part of the total at the top.")
                    }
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
                }
            }
            .navigationDestination(isPresented: $showingActivity) {
                ActivityView()
            }
            .onChange(of: tabReselectCount) {
                path.removeAll()
            }
            // Runs on appear too: a tap that cold-launches the app sets this before the tab exists.
            .task(id: router.opensReview) {
                guard router.opensReview else { return }
                router.opensReview = false
                // Everything may have been reviewed since the reminder went out.
                if reviewCount > 0 {
                    showingReview = true
                }
            }
            .sheet(isPresented: $showingPeriodPicker) {
                PeriodPicker(range: range, selected: overview.interval, spendingDates: spendingDates, allowsRangeChange: true, availableFrom: expenses.last?.date) { chosenRange, date in
                    range = chosenRange
                    offset = chosenRange.offset(of: date)
                }
            }
            .sheet(isPresented: $showingReview) {
                ReviewSheet()
            }
            // Payments can arrive while the app is open; trusted shops are logged right away.
            .onChange(of: pendingExpenses.count, initial: true) {
                AutoLog.run(in: modelContext)
            }
            .sheet(isPresented: $showingNewBudget) {
                // Shared budgets are made from a friend's page; this tab is for your own.
                BudgetEditorSheet(target: .new(friend: nil), allowsSharing: false)
            }
            .sheet(isPresented: $showingSetup) {
                BudgetSetupView()
            }
        }
    }

    private enum BudgetSection: Hashable {
        case repeating, limited, noLimit, noBudget
    }

    /// The budget sections that have something to show: repeating, limited, no limit, then spending
    /// with no budget.
    private func budgetSections(_ overview: BudgetOverview, fixedStatuses: [FixedBudgetStatus]) -> [BudgetSection] {
        var sections: [BudgetSection] = []
        if overview.groups.contains(where: { $0.limit != nil }) {
            sections.append(.repeating)
        }
        if !fixedStatuses.isEmpty {
            sections.append(.limited)
        }
        if overview.groups.contains(where: { $0.limit == nil }) {
            sections.append(.noLimit)
        }
        if overview.ungroupedSpent > 0 {
            sections.append(.noBudget)
        }
        return sections
    }

    /// The section header: its title, and Edit on the first one only (one Edit for every budget).
    private func budgetHeader(_ title: String, showsEdit: Bool) -> some View {
        HStack {
            SectionLabel(title)
            Spacer()
            if showsEdit {
                Button("Edit", systemImage: "pencil") {
                    path.append(.editBudgets)
                }
                .labelStyle(.titleAndIcon)
                .font(.body.weight(.semibold))
                .textCase(nil)
                .accessibilityIdentifier("editBudgets")
            }
        }
    }

    private func repeatingSection(_ overview: BudgetOverview, showsEdit: Bool) -> some View {
        groupsSection("Repeating", statuses: overview.groups.filter { $0.limit != nil }, overview: overview, showsEdit: showsEdit)
    }

    private func noLimitSection(_ overview: BudgetOverview, showsEdit: Bool) -> some View {
        groupsSection("No limit", statuses: overview.groups.filter { $0.limit == nil }, overview: overview, showsEdit: showsEdit)
    }

    private func groupsSection(_ title: String, statuses: [GroupBudgetStatus], overview: BudgetOverview, showsEdit: Bool) -> some View {
        Section {
            ForEach(statuses) { status in
                NavigationLink(value: ExpensesRoute.allExpenses(.group(status.group))) {
                    BudgetStatusRow(status: status, isPast: overview.isPast)
                }
                .dbCardRow()
            }
        } header: {
            budgetHeader(title, showsEdit: showsEdit)
        }
    }

    private func noBudgetSection(_ overview: BudgetOverview, showsEdit: Bool) -> some View {
        Section {
            NavigationLink(value: ExpensesRoute.allExpenses(.noGroup)) {
                UngroupedRow(spent: overview.ungroupedSpent)
            }
            .dbCardRow()
        } header: {
            budgetHeader("No budget", showsEdit: showsEdit)
        }
    }

    /// One-off totals (a trip, a project), kept apart from the period total at the top.
    private func limitedSection(_ fixedStatuses: [FixedBudgetStatus], showsEdit: Bool) -> some View {
        Section {
            ForEach(fixedStatuses) { status in
                NavigationLink(value: ExpensesRoute.allExpenses(.group(status.group))) {
                    FixedBudgetRow(status: status)
                }
                .dbCardRow()
            }
        } header: {
            budgetHeader("Limited", showsEdit: showsEdit)
        }
    }

    /// "2 this week": the number only counts the period on screen, while the list shows everything.
    private func allExpensesCount(_ overview: BudgetOverview) -> String {
        let count = expenses.filter { overview.interval.contains($0.date) }.count
        return "\(count) \(periodTitle(range: overview.period, offset: overview.offset).lowercased())"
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
    /// Spent in limited (fixed) budgets this period: in the All spending line, not against the limit.
    var fixedSpent: Decimal = 0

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
                Text("\(overview.limitedSpent.formatted(.currency(code: AppCurrency.code))) spent of \(limit.formatted(.currency(code: AppCurrency.code)))")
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
            let totals = BudgetCardTotals(overview: overview, fixedSpent: fixedSpent)
            if totals.showsAll {
                Divider()
                    .overlay(.white.opacity(0.25))
                    .padding(.top, 8)
                HStack {
                    Text("All spending \(periodTitle(range: overview.period, offset: overview.offset).lowercased())")
                    Spacer(minLength: 8)
                    Text(totals.all, format: .currency(code: AppCurrency.code))
                        .fontWeight(.semibold)
                        .dbNumberStyle()
                }
                .font(.subheadline)
                Text(totals.parts.map { "\($0.name) \($0.amount.formatted(.currency(code: AppCurrency.code)))" }.joined(separator: " · "))
                    .font(.caption)
                    .opacity(0.8)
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
        let used = limit > 0 ? min(Double(truncating: (overview.limitedSpent / limit) as NSDecimalNumber), 1) : 0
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
        BudgetBarLevel(used: used).color(normal: .white)
    }
}

private struct ReviewBanner: View {
    let count: Int
    var autoLogged = 0

    /// Orange when something waits on you; the brand color when it's only news.
    private var tone: Color {
        count > 0 ? .orange : .dbAccent
    }

    private var title: String {
        if count > 0 {
            return count == 1 ? "1 to review" : "\(count) to review"
        }
        return autoLogged == 1 ? "1 logged automatically" : "\(autoLogged) logged automatically"
    }

    var body: some View {
        HStack {
            Label(title, systemImage: count > 0 ? "tray.full" : "bolt.fill")
            Spacer()
            Image(systemName: "chevron.right")
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(tone)
        .padding(.horizontal, 14)
        .frame(minHeight: 44)
        .background(tone.opacity(0.14), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

/// Pending card payments and shared expenses waiting for a group.
private struct ReviewSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var loggingPending: PendingExpense?
    @State private var refund: RefundRequest?
    @State private var confirmingRefund = false
    @Environment(\.modelContext) private var modelContext

    var body: some View {
        NavigationStack {
            List {
                ExpenseInboxSections(loggingPending: $loggingPending) { request in
                    refund = request
                    confirmingRefund = true
                }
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
            .confirmationModal(
                isPresented: $confirmingRefund,
                title: refund?.title ?? "",
                message: refund?.message ?? "",
                confirmLabel: refund?.isFull == true ? "Delete Expense" : "Take It Off",
                confirmIcon: refund?.isFull == true ? "trash" : "arrow.uturn.backward",
                successMessage: refund?.successMessage ?? "",
                isDestructive: refund?.isFull == true,
                onConfirm: {
                    if let refund {
                        applyRefund(refund, in: modelContext)
                    }
                }
            )
        }
    }
}

private struct ReviewEmptyState: View {
    @Query private var pendingExpenses: [PendingExpense]
    @Query private var expenses: [Expense]

    var body: some View {
        if pendingExpenses.isEmpty && !expenses.contains(where: \.needsCategorizing) && AutoLog.recent(expenses).isEmpty {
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
        BudgetBarLevel(used: status.fractionUsed).color(normal: .dbAccent)
    }
}

/// A fixed budget: what's left of its total, spent since its start date.
struct FixedBudgetRow: View {
    let status: FixedBudgetStatus

    var body: some View {
        HStack(spacing: DBMetrics.rowSpacing) {
            GroupIcon(group: status.group, size: 36)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(status.group.name)
                        .font(.body.weight(.medium))
                        .lineLimit(2)
                    Spacer(minLength: 8)
                    Text(leftText)
                        .font(.dbAmount)
                        .dbNumberStyle()
                        .foregroundStyle(status.isOver ? Color.dbNegative : Color.dbInk)
                        .fixedSize()
                }
                ProgressView(value: min(status.fractionUsed, 1))
                    .tint(barColor)
                Text("\(status.spent.formatted(.currency(code: AppCurrency.code))) spent of \(status.limit.formatted(.currency(code: AppCurrency.code))) · since \(status.start.formatted(.dateTime.day().month(.abbreviated)))")
                    .font(.caption)
                    .foregroundStyle(Color.dbMuted)
            }
        }
        .padding(.vertical, 2)
    }

    private var leftText: String {
        let amount = abs(status.left).formatted(.currency(code: AppCurrency.code))
        return status.isOver ? "\(amount) over" : "\(amount) left"
    }

    private var barColor: Color {
        BudgetBarLevel(used: status.fractionUsed).color(normal: .dbAccent)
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

extension BudgetBarLevel {
    func color(normal: Color) -> Color {
        switch self {
        case .normal:
            return normal
        case .nearing:
            return .yellow
        case .close:
            return .orange
        case .over:
            return .dbNegative
        }
    }
}
