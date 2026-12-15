import SwiftUI
import SwiftData

/// Two-part bar: what you paid (accent) and what your friend paid (muted), out of the limit
/// (or of what was spent, without one).
struct SharedBudgetBar: View {
    let status: SharedBudgetStatus
    var height: CGFloat = 8
    var mine: Color = .dbAccent
    var theirs: Color = .dbMuted
    var track: Color = .dbSeparator

    var body: some View {
        GeometryReader { proxy in
            HStack(spacing: 0) {
                mine.frame(width: proxy.size.width * status.myFraction)
                theirs.frame(width: proxy.size.width * status.friendFraction)
                Spacer(minLength: 0)
            }
            .background(track)
            .clipShape(Capsule())
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// The budget's icon in its colour, like personal budgets.
struct SharedBudgetIcon: View {
    let budget: SharedBudget
    var size: CGFloat = 32

    var body: some View {
        GroupIcon(name: budget.name, iconName: budget.displayIconName, color: GroupStyle.color(named: budget.displayColorName) ?? .blue, size: size)
    }
}

/// A shared budget in a list: both avatars, name, what's left and the two-part bar.
struct SharedBudgetRow: View {
    let budget: SharedBudget
    let friend: Friend
    let status: SharedBudgetStatus
    var showsFriendName = true
    /// What's owed for the budget's open expenses; shown on the friend's page.
    var balance: Decimal?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: DBMetrics.rowSpacing) {
                // The friend's badge says who it's with; on their own page that's already clear.
                if showsFriendName {
                    ZStack(alignment: .bottomTrailing) {
                        SharedBudgetIcon(budget: budget, size: 40)
                            .padding(.trailing, 6)
                            .padding(.bottom, 6)
                        FriendAvatar(name: friend.name, photoData: friend.displayPhoto, iconName: friend.iconName, size: 20)
                            .overlay(RoundedRectangle.dbTile(size: 20).strokeBorder(Color.dbSurface, lineWidth: 2))
                    }
                } else {
                    SharedBudgetIcon(budget: budget, size: 40)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(showsFriendName ? "\(budget.name) with \(friend.name)" : budget.name)
                        .font(.body.weight(.semibold))
                        .lineLimit(2)
                    Text(captionText)
                        .font(.caption)
                        .foregroundStyle(Color.dbMuted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                Spacer(minLength: 8)
                Text(leftText)
                    .font(.dbAmount)
                    .dbNumberStyle()
                    .foregroundStyle(status.isOver ? Color.dbNegative : Color.dbInk)
                    .fixedSize()
            }
            SharedBudgetBar(status: status)
            if let balance, balance != 0 {
                Text(balance > 0 ? "\(friend.name) owes you +\(balance.formatted(.currency(code: AppCurrency.code)))" : "You owe \(friend.name) −\((-balance).formatted(.currency(code: AppCurrency.code)))")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(balance > 0 ? Color.dbPositive : Color.dbNegative)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private var captionText: String {
        let scope = budget.isFixed ? "" : " this \(budget.period.rawValue.lowercased())"
        guard let limit = status.limit else { return budget.isFixed ? "No limit · total" : "No limit · \(budget.period.adjective)" }
        return "\(status.spent.formatted(.currency(code: AppCurrency.code))) spent of \(limit.formatted(.currency(code: AppCurrency.code)))\(scope)"
    }

    private var leftText: String {
        guard let left = status.left else {
            return "\(status.spent.formatted(.currency(code: AppCurrency.code))) spent"
        }
        let amount = abs(left).formatted(.currency(code: AppCurrency.code))
        return status.isOver ? "\(amount) over" : "\(amount) left"
    }
}

/// One shared budget: what's left, who paid what, and this period's expenses.
struct SharedBudgetDetailView: View {
    let budgetID: UUID
    @Query(sort: \Expense.date, order: .reverse) private var expenses: [Expense]
    @Query private var friends: [Friend]
    @State private var showingEdit = false
    @State private var showingAdd = false
    @State private var showingSettleUp = false
    @State private var showsSettled = false
    @State private var viewingExpense: Expense?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    private var service = SharedBudgetService.shared

    init(budgetID: UUID) {
        self.budgetID = budgetID
    }

    private var budget: SharedBudget? { service.budget(id: budgetID) }

    private var friend: Friend? {
        guard let budget else { return nil }
        return friends.first { $0.connectionID == budget.connectionID && $0.linkedUserID != nil }
    }

    var body: some View {
        Group {
            if let budget, let friend {
                content(budget: budget, friend: friend)
            } else {
                ContentUnavailableView("Shared budget removed", systemImage: "person.2.slash", description: Text("It was deleted, or you're no longer connected."))
            }
        }
        .dbScreenBackground()
        .navigationBarTitleDisplayMode(.large)
    }

    private func cardTitle(status: SharedBudgetStatus, budget: SharedBudget) -> String {
        let scope = budget.isFixed ? "" : " this \(budget.period.rawValue.lowercased())"
        if status.left == nil {
            return "Spent\(scope)"
        }
        if status.isOver {
            return "Over\(scope)"
        }
        return "Left\(scope)"
    }

    private func cardSubtitle(status: SharedBudgetStatus) -> String {
        guard let limit = status.limit else { return "No limit" }
        return "\(status.spent.formatted(.currency(code: AppCurrency.code))) spent of \(limit.formatted(.currency(code: AppCurrency.code)))"
    }

    /// Who owes whom for this budget's open expenses.
    private func balanceLabel(_ balance: Decimal, friend: Friend) -> String {
        if balance > 0 {
            return "\(friend.name) owes you"
        }
        if balance < 0 {
            return "You owe \(friend.name)"
        }
        return "All square for this budget"
    }

    private func content(budget: SharedBudget, friend: Friend) -> some View {
        let status = budget.status(in: expenses)
        let tagged = expenses.filter { $0.sharedBudgetID == budget.id }
        // Debts don't reset with the period: every unpaid one stays open until it's settled.
        let open = tagged.filter { !$0.isSettled }
        let settled = budget.expenses(in: expenses).filter(\.isSettled)
        let balance = open.netBalance
        return List {
            Section {
                HStack(spacing: DBMetrics.rowSpacing) {
                    SharedBudgetIcon(budget: budget, size: 40)
                    Text("Shared with \(friend.name)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.dbMuted)
                }
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 12, trailing: 0))

                VStack(alignment: .leading, spacing: 8) {
                    Text(cardTitle(status: status, budget: budget))
                        .font(.subheadline)
                        .opacity(0.85)
                    Text(abs(status.left ?? status.spent), format: .currency(code: AppCurrency.code))
                        .font(.dbHeroNumber)
                        .dbNumberStyle()
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Text(cardSubtitle(status: status))
                        .font(.subheadline)
                        .opacity(0.85)
                    SharedBudgetBar(status: status, height: 10, mine: .white, theirs: .white.opacity(0.5), track: .white.opacity(0.2))
                        .padding(.top, 4)
                    HStack(spacing: 16) {
                        Label("You paid \(status.paidByMe.formatted(.currency(code: AppCurrency.code)))", systemImage: "square.fill")
                        Label("\(friend.name) paid \(status.paidByFriend.formatted(.currency(code: AppCurrency.code)))", systemImage: "square.fill")
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white.opacity(0.6), .white)
                    }
                    .font(.footnote.weight(.semibold))
                    .labelStyle(.titleAndIcon)
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(DBMetrics.cardPadding)
                .background(Color.dbBrand, in: RoundedRectangle(cornerRadius: DBMetrics.cardRadius, style: .continuous))
                .listRowInsets(EdgeInsets())

                // What's owed for this budget, next to the action that clears it.
                HStack(spacing: DBMetrics.rowSpacing) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(balanceLabel(balance, friend: friend))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.dbMuted)
                        Text(balance, format: .currency(code: AppCurrency.code).sign(strategy: .always(showZero: false)))
                            .font(.title2.weight(.heavy))
                            .dbNumberStyle()
                            .foregroundStyle(BalanceCard<EmptyView>.color(for: balance))
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("sharedBudgetBalance")
                    Spacer(minLength: 8)
                    Button("Settle up", systemImage: "checkmark") {
                        showingSettleUp = true
                    }
                    .dbSecondaryButton()
                    .disabled(open.isEmpty)
                }
                .padding(DBMetrics.cardPadding)
                .background(Color.dbSurface, in: RoundedRectangle(cornerRadius: DBMetrics.cardRadius, style: .continuous))
                .listRowInsets(EdgeInsets(top: 12, leading: 0, bottom: 0, trailing: 0))

                actionTile("Add expense", systemImage: "plus", isPrimary: true) {
                    showingAdd = true
                }
                .listRowInsets(EdgeInsets(top: 12, leading: 0, bottom: 0, trailing: 0))
            }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)

            Section {
                if open.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Nothing open")
                            .font(.body.weight(.semibold))
                        Text(tagged.isEmpty ? "Add an expense with \(friend.name) and pick this budget." : "Everything in this budget is settled.")
                            .font(.caption)
                            .foregroundStyle(Color.dbMuted)
                    }
                    .padding(.vertical, 4)
                }
                ForEach(open) { expense in
                    expenseButton(expense)
                }
            } header: {
                SectionLabel("Open · \(open.count)")
            }
            .dbCardRow()

            if !settled.isEmpty {
                Section {
                    Button(showsSettled ? "Hide settled" : "Show settled (\(settled.count))", systemImage: showsSettled ? "chevron.up" : "chevron.down") {
                        withAnimation {
                            showsSettled.toggle()
                        }
                    }
                    .labelStyle(.titleAndIcon)
                    if showsSettled {
                        ForEach(settled) { expense in
                            expenseButton(expense)
                        }
                    }
                } header: {
                    SectionLabel(budget.isFixed ? "Settled" : "Settled this \(budget.period.rawValue.lowercased())")
                }
                .dbCardRow()
            }
        }
        .navigationTitle(budget.name)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Edit", systemImage: "pencil") {
                    showingEdit = true
                }
                .labelStyle(.titleAndIcon)
            }
        }
        .confirmationModal(
            isPresented: $showingSettleUp,
            title: "Settle \(budget.name)?",
            message: "This marks this budget's open expenses with \(friend.name) as paid.",
            confirmLabel: "Settle Up",
            confirmIcon: "checkmark.circle",
            successMessage: "\(budget.name) settled",
            isDestructive: false
        ) {
            settleUpExpenses(open, with: friend, in: modelContext)
        }
        .sheet(isPresented: $showingEdit) {
            BudgetEditorSheet(target: .shared(budget)) { deleted in
                if deleted { dismiss() }
            }
        }
        .sheet(isPresented: $showingAdd) {
            ExpenseNewView(friend: friend, sharedBudget: budget)
        }
        .sheet(item: $viewingExpense) { expense in
            ExpenseDetailView(expense: expense)
        }
    }

    private func expenseButton(_ expense: Expense) -> some View {
        Button {
            viewingExpense = expense
        } label: {
            ExpenseRow(expense: expense, showsBudget: false)
                .contentShape(Rectangle())
        }
        .tint(.primary)
        .settleSwipeAction(for: expense, in: modelContext)
    }

    private func actionTile(_ title: String, systemImage: String, isPrimary: Bool = false, isEnabled: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: systemImage)
                    .font(.headline)
                Text(title)
                    .font(.caption.weight(.bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: 60)
            .foregroundStyle(isPrimary ? Color.white : Color.dbInk)
            .background(isPrimary ? Color.dbBrand : Color.dbSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.4)
    }
}
