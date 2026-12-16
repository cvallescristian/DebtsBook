import SwiftUI
import SwiftData

/// A friend's page: who owes what, what's still open (settle all or some), and how to remind them.
struct FriendDetailView: View {

    let friend: Friend
    @State private var showingFriendEdit = false
    @State private var showingExpenseNew = false
    @State private var viewingExpense: Expense?
    @State private var showingSettleUpConfirmation = false
    @State private var showingInviteFriend = false
    @State private var showingDisconnectConfirmation = false
    @State private var showingSignInRequired = false
    @State private var isSyncingExpenses = false
    @State private var showingDisconnectError = false
    @State private var isSelecting = false
    @State private var selected: Set<PersistentIdentifier> = []
    @State private var showsSettled = false
    @State private var showingConnect = false
    @State private var showingRequestOptions = false
    @State private var reminderResult: String?
    @State private var reminderTitle = "Reminder"
    @State private var requests = FriendRequestService.shared
    @State private var showingSharedNew = false
    private var sharedBudgets = SharedBudgetService.shared

    // Written out: the private property above makes the synthesized init private, which older
    // Xcode versions (CI) don't let #Preview use.
    init(friend: Friend) {
        self.friend = friend
    }
    @Environment(\.expandFriendAvatar) private var expandFriendAvatar
    var authService = AuthService.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query private var expenses: [Expense]
    @Query private var activities: [Activity]

    private var friendsExpenses: [Expense] {
        expenses
            .filter { $0.friend?.persistentModelID == friend.persistentModelID }
            .sorted { $0.date > $1.date }
    }

    private var friendsActivities: [Activity] {
        activities
            .filter { $0.friend?.persistentModelID == friend.persistentModelID }
            .sorted { $0.date > $1.date }
    }

    private var openExpenses: [Expense] {
        friendsExpenses.filter { !$0.isSettled }
    }

    private var settledExpenses: [Expense] {
        friendsExpenses.filter(\.isSettled)
    }

    private var balance: Decimal {
        friendsExpenses.netBalance
    }

    private var balanceLabel: String {
        if balance > 0 {
            return "\(friend.name) owes you"
        }
        if balance < 0 {
            return "You owe \(friend.name)"
        }
        return "All square"
    }

    private var balanceChip: String {
        if friendsExpenses.isEmpty {
            return "No expenses with \(friend.name) yet"
        }
        let count = openExpenses.count
        return count == 1 ? "1 open expense" : "\(count) open expenses"
    }

    private var hasUnsyncedData: Bool {
        guard friend.connectionID != nil && friend.linkedUserID != nil else { return false }
        return friendsExpenses.contains { $0.remoteID == nil } || friendsActivities.contains { $0.remoteID == nil }
    }

    private var connectionText: String {
        if friend.linkedUserID != nil {
            if let lastSyncedAt = friend.lastSyncedAt {
                return "Connected · synced \(lastSyncedAt.formatted(.relative(presentation: .named)))"
            }
            return "Connected"
        }
        if let request = requests.outgoingRequest(for: friend) {
            return request.isDeclined ? "Request declined" : "Request sent"
        }
        if friend.connectionID != nil {
            return "Invite pending"
        }
        return "Not connected"
    }

    private var selectedTotal: Decimal {
        openExpenses.filter { selected.contains($0.persistentModelID) }.map(\.signedAmount).reduce(0, +)
    }

    /// This month's shared spending, and how much of it you paid.
    private var thisMonth: (total: Decimal, paidShare: Int?) {
        let month = BudgetPeriod.month.dateInterval()
        let inMonth = friendsExpenses.filter { month.contains($0.date) }
        let total = inMonth.map(\.amount).reduce(0, +)
        guard total > 0 else { return (0, nil) }
        let paid = inMonth.filter(\.paidByMe).map(\.amount).reduce(0, +)
        return (total, Int((Double(truncating: (paid / total) as NSDecimalNumber) * 100).rounded()))
    }

    private var reminderMessage: String {
        let titles = openExpenses.prefix(4).map(\.title).joined(separator: ", ")
        let amount = balance.formatted(.currency(code: AppCurrency.code))
        return "Hi \(friend.name)! Just a reminder: you owe me \(amount) for \(titles). Thanks! 🙂"
    }

    var body: some View {
        // After a delete the page can render once more while it closes; reading a deleted friend crashes.
        if friend.isDeleted || friend.modelContext == nil {
            Color.dbBackground
        } else {
            content
        }
    }

    private var content: some View {
        List {
            Section {
                header
                BalanceCard(label: balanceLabel, amount: balance, chip: balanceChip)
                actions
            }
            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 10, trailing: 0))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)

            if let request = requests.outgoingRequest(for: friend) {
                Section {
                    HStack {
                        Label(request.isDeclined ? "\(request.recipientLabel) declined your request" : "Request sent to \(request.recipientLabel)",
                              systemImage: request.isDeclined ? "xmark.circle" : "paperplane")
                            .font(.subheadline)
                            .lineLimit(2)
                        Spacer()
                        Button(request.isDeclined ? "Dismiss" : "Cancel") {
                            Task { await requests.cancel(request) }
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.dbNegative)
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Cancel request")
                    }
                }
                .dbCardRow()
            }

            if hasUnsyncedData {
                Section {
                    Button {
                        syncPendingData()
                    } label: {
                        Label(isSyncingExpenses ? "Syncing…" : "Some info hasn't synced yet. Tap to sync.", systemImage: "arrow.triangle.2.circlepath")
                            .font(.subheadline)
                    }
                    .disabled(isSyncingExpenses)
                }
                .dbCardRow()
            }

            if friend.linkedUserID != nil {
                sharedBudgetsSection
            }

            if friendsExpenses.isEmpty {
                emptySections
            } else {
                openSection
                settledSection
                togetherSection
            }
        }
        .dbScreenBackground()
        // Room for the selection bar so it never covers the last open expense.
        .contentMargins(.bottom, isSelecting ? MainTabBar.reservedHeight + 70 : MainTabBar.reservedHeight, for: .scrollContent)
        .safeAreaInset(edge: .bottom) {
            if isSelecting && !selected.isEmpty {
                selectionBar
            }
        }
        .addExpensePicksFriend(friend)
        .navigationTitle(friend.name)
        .toolbar {
            ToolbarItemGroup(placement: .confirmationAction) {
                NavigationLink {
                    FriendActivityView(friend: friend)
                } label: {
                    Image(systemName: "clock.arrow.circlepath")
                }
                .accessibilityLabel("Activity")

                Button {
                    showingFriendEdit = true
                } label: {
                    Image(systemName: "square.and.pencil")
                }
                .accessibilityLabel("Edit Friend")
            }
        }
        .confirmationModal(
            isPresented: $showingSettleUpConfirmation,
            title: "Settle up with \(friend.name)?",
            message: "This marks all of \(friend.name)'s open expenses as paid.",
            confirmLabel: "Settle Up",
            confirmIcon: "checkmark.circle",
            successMessage: "Settled up with \(friend.name)",
            isDestructive: false
        ) {
            settleUp()
        }
        // On the page, not the section: a sheet inside a List row closes when the list redraws.
        .sheet(isPresented: $showingSharedNew) {
            BudgetEditorSheet(target: .new(friend: friend))
        }
        .sheet(isPresented: $showingFriendEdit) {
            FriendEditView(friend: friend, onDelete: { dismiss() })
        }
        .sheet(isPresented: $showingExpenseNew) {
            ExpenseNewView(friend: friend)
        }
        .sheet(item: $viewingExpense) { expense in
            ExpenseDetailView(expense: expense)
        }
        .sheet(isPresented: $showingInviteFriend) {
            InviteFriendView(friend: friend)
        }
        .sheet(isPresented: $showingConnect) {
            ConnectFriendSheet(friend: friend)
        }
        .confirmationDialog("Friend request", isPresented: $showingRequestOptions, titleVisibility: .hidden) {
            Button("Share an invite link instead") {
                showingInviteFriend = true
            }
            Button("Cancel request", role: .destructive) {
                if let request = requests.outgoingRequest(for: friend) {
                    Task { await requests.cancel(request) }
                }
            }
        }
        .alert(reminderTitle, isPresented: Binding(get: { reminderResult != nil }, set: { if !$0 { reminderResult = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(reminderResult ?? "")
        }
        .sheet(isPresented: $showingSignInRequired) {
            SignInRequiredView()
        }
        .confirmationModal(
            isPresented: $showingDisconnectConfirmation,
            title: "Disconnect from \(friend.name)?",
            message: "This stops syncing shared expenses between your accounts. You'll each keep your own copy of the history so far.",
            confirmLabel: "Disconnect",
            confirmIcon: "link",
            successMessage: "Disconnected from \(friend.name)"
        ) {
            let succeeded = await ConnectService.shared.disconnect(friend: friend, context: modelContext)
            if !succeeded {
                showingDisconnectError = true
            }
            return succeeded
        }
        .alert("Couldn't Disconnect", isPresented: $showingDisconnectError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(ConnectService.shared.lastError ?? "Please check your connection and try again.")
        }
        .task {
            await refreshFromRemote()
            await requests.refresh()
        }
        .refreshable {
            await refreshFromRemote()
        }
    }

    // MARK: - Header and actions

    private var header: some View {
        HStack(spacing: DBMetrics.rowSpacing) {
            Button {
                expandFriendAvatar?(friend)
            } label: {
                FriendAvatar(name: friend.name, photoData: friend.displayPhoto, iconName: friend.iconName, size: 56)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Show \(friend.name)'s photo")

            VStack(alignment: .leading, spacing: 2) {
                Button(action: connectionAction) {
                    HStack(spacing: 4) {
                        Text(connectionText)
                        if friend.linkedUserID == nil {
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.bold))
                        }
                    }
                    .font(.body.weight(.medium))
                    .foregroundStyle(friend.linkedUserID == nil ? Color.dbAccent : Color.dbMuted)
                }
                .buttonStyle(.plain)
                .accessibilityHint(friend.linkedUserID == nil ? "Invite \(friend.name) to connect" : "Disconnect")
            }
            Spacer()
        }
        .padding(.bottom, 12)
    }

    private func connectionAction() {
        if friend.linkedUserID != nil {
            showingDisconnectConfirmation = true
        } else if requests.outgoingRequest(for: friend) != nil {
            showingRequestOptions = true
        } else if authService.isSignedIn {
            showingConnect = true
        } else {
            showingSignInRequired = true
        }
    }

    private func sendReminder() {
        Task {
            let titles = openExpenses.prefix(4).map(\.title).joined(separator: ", ")
            let sent = await requests.remind(friend, amount: balance, summary: titles)
            reminderTitle = "Reminder"
            reminderResult = sent ? "\(friend.name) was notified." : (requests.lastError ?? "Couldn't send the reminder.")
        }
    }

    private var actions: some View {
        HStack(spacing: 8) {
            actionTile(friendsExpenses.isEmpty ? "Add first expense" : "Add expense", systemImage: "plus", isPrimary: true) {
                showingExpenseNew = true
            }
            if friendsExpenses.isEmpty && friend.linkedUserID == nil && requests.outgoingRequest(for: friend) == nil {
                actionTile("Invite \(friend.name)", systemImage: "link") {
                    connectionAction()
                }
            } else {
                actionTile("Settle up", systemImage: "checkmark", isEnabled: !openExpenses.isEmpty) {
                    showingSettleUpConfirmation = true
                }
                if balance <= 0 {
                    // Looks off, but a tap says why instead of doing nothing.
                    Button {
                        explainNothingToRemind()
                    } label: {
                        tileLabel("Remind", systemImage: friend.linkedUserID != nil ? "bell" : "bubble.left", isPrimary: false)
                            .opacity(0.4)
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue("Dimmed")
                    .accessibilityHint(nothingToRemindReason)
                } else if friend.linkedUserID != nil {
                    // Connected: a push on their phone, at most once a day.
                    actionTile("Remind", systemImage: "bell") {
                        sendReminder()
                    }
                } else {
                    // Not connected: share a ready message (WhatsApp, Messages…).
                    ShareLink(item: reminderMessage) {
                        tileLabel("Remind", systemImage: "bubble.left", isPrimary: false)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.top, 10)
    }

    private var nothingToRemindReason: String {
        if balance < 0 {
            let owed = (-balance).formatted(.currency(code: AppCurrency.code))
            return "You owe \(friend.name) \(owed), so there's nothing to remind them about."
        }
        return "You and \(friend.name) are all square."
    }

    private func explainNothingToRemind() {
        reminderTitle = "Nothing to remind"
        reminderResult = nothingToRemindReason
    }

    private func actionTile(_ title: String, systemImage: String, isPrimary: Bool = false, isEnabled: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            tileLabel(title, systemImage: systemImage, isPrimary: isPrimary)
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.4)
    }

    private func tileLabel(_ title: String, systemImage: String, isPrimary: Bool) -> some View {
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

    // MARK: - Expenses

    private var openSection: some View {
        Section {
            if openExpenses.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Nothing open")
                        .font(.body.weight(.semibold))
                    Text("Everything with \(friend.name) is settled.")
                        .font(.caption)
                        .foregroundStyle(Color.dbMuted)
                }
                .padding(.vertical, 4)
            }
            ForEach(openExpenses) { expense in
                Button {
                    if isSelecting {
                        toggleSelection(expense)
                    } else {
                        viewingExpense = expense
                    }
                } label: {
                    HStack(spacing: DBMetrics.rowSpacing) {
                        if isSelecting {
                            SelectionBox(isOn: selected.contains(expense.persistentModelID))
                        }
                        ExpenseRow(expense: expense)
                    }
                    .contentShape(Rectangle())
                }
                .tint(.primary)
                .accessibilityAddTraits(isSelecting && selected.contains(expense.persistentModelID) ? [.isSelected] : [])
                .settleSwipeAction(for: expense, in: modelContext)
            }
        } header: {
            HStack {
                SectionLabel("Open · \(openExpenses.count)")
                Spacer()
                if openExpenses.count > 1 {
                    Button(isSelecting ? "Cancel" : "Settle some") {
                        isSelecting.toggle()
                        selected.removeAll()
                    }
                    .font(.subheadline.weight(.semibold))
                    .textCase(nil)
                }
            }
        }
        .dbCardRow()
    }

    @ViewBuilder
    private var settledSection: some View {
        if !settledExpenses.isEmpty {
            Section {
                if showsSettled {
                    ForEach(settledExpenses) { expense in
                        Button {
                            viewingExpense = expense
                        } label: {
                            ExpenseRow(expense: expense)
                        }
                        .tint(.primary)
                        .settleSwipeAction(for: expense, in: modelContext)
                    }
                }
                Button(showsSettled ? "Hide settled" : "Show \(settledExpenses.count) settled") {
                    withAnimation {
                        showsSettled.toggle()
                    }
                }
                .font(.body.weight(.semibold))
            } header: {
                SectionLabel("Settled")
            }
            .dbCardRow()
        }
    }

    private var sharedBudgetsSection: some View {
        Section {
            ForEach(sharedBudgets.budgets(for: friend)) { budget in
                NavigationLink {
                    SharedBudgetDetailView(budgetID: budget.id)
                } label: {
                    SharedBudgetRow(budget: budget, friend: friend, status: budget.status(in: expenses), showsFriendName: false, balance: friendsExpenses.filter { $0.sharedBudgetID == budget.id && !$0.isSettled }.netBalance)
                }
            }
            let outside = expensesOutsideSharedBudgets(friendsExpenses, budgets: sharedBudgets.budgets(for: friend))
            if !sharedBudgets.budgets(for: friend).isEmpty && !outside.isEmpty {
                NavigationLink {
                    FriendNoBudgetView(friend: friend)
                } label: {
                    NoSharedBudgetRow(expenses: outside)
                }
            }
            Button {
                showingSharedNew = true
            } label: {
                Label("Share a budget with \(friend.name)", systemImage: "person.2.fill")
                    .font(.subheadline.weight(.semibold))
            }
        } header: {
            SectionLabel("Shared budgets")
        }
        .dbCardRow()
    }

    @ViewBuilder
    private var togetherSection: some View {
        let month = thisMonth
        if month.total > 0 {
            Section {
                LabeledContent("Spent together") {
                    Text(month.total, format: .currency(code: AppCurrency.code))
                        .dbNumberStyle()
                }
                if let paidShare = month.paidShare {
                    LabeledContent("You paid", value: "\(paidShare)%")
                }
            } header: {
                SectionLabel("Together this month")
            }
            .dbCardRow()
        }
    }

    @ViewBuilder
    private var emptySections: some View {
        if friend.linkedUserID == nil && requests.outgoingRequest(for: friend) == nil {
            Section {
                Label("Invite \(friend.name) to connect: you'll both see the same expenses and balance, updated live.", systemImage: "lightbulb")
                    .font(.subheadline)
            }
            .dbCardRow()
        }
        Section {
            VStack(alignment: .leading, spacing: 2) {
                Text("Nothing here yet")
                    .font(.body.weight(.semibold))
                Text("Tap Add first expense to add what you shared with \(friend.name).")
                    .font(.caption)
                    .foregroundStyle(Color.dbMuted)
            }
            .padding(.vertical, 4)
        } header: {
            SectionLabel("Expenses")
        }
        .dbCardRow()
    }

    private var selectionBar: some View {
        HStack {
            Text("\(selected.count) selected · \(abs(selectedTotal).formatted(.currency(code: AppCurrency.code)))")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.dbBackground)
            Spacer()
            Button("Settle \(abs(selectedTotal).formatted(.currency(code: AppCurrency.code)))", systemImage: "checkmark.circle") {
                settleSelected()
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("settleSelectedButton")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color.dbInk, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .padding(.horizontal)
        // Sit above the floating tab bar, not behind it.
        .padding(.bottom, MainTabBar.reservedHeight + 8)
    }

    private func toggleSelection(_ expense: Expense) {
        if selected.contains(expense.persistentModelID) {
            selected.remove(expense.persistentModelID)
        } else {
            selected.insert(expense.persistentModelID)
        }
    }

    /// Settles only the picked expenses, each logged as paid like a single swipe.
    private func settleSelected() {
        for expense in openExpenses where selected.contains(expense.persistentModelID) {
            toggleSettled(for: expense, in: modelContext)
        }
        selected.removeAll()
        isSelecting = false
    }

    private func refreshFromRemote() async {
        // pullFriends also detects a friend's linkedUserID newly resolving (their invite
        // just got redeemed) and re-pushes that friend's expenses/activities to fix up
        // anything that went out before the connection was fully established.
        await FriendSyncService.shared.pullFriends(into: modelContext)
        if friend.linkedUserID != nil {
            await ExpenseSyncService.shared.pullExpenses(into: modelContext, for: friend)
            await ActivitySyncService.shared.pullActivities(into: modelContext, for: friend)
        }
    }

    private func syncPendingData() {
        isSyncingExpenses = true
        Task {
            await ExpenseSyncService.shared.pushAll(for: friend, expenses: friendsExpenses)
            await ActivitySyncService.shared.pushAll(for: friend, activities: friendsActivities)
            isSyncingExpenses = false
        }
    }

    private func settleUp() {
        settleUpExpenses(friendsExpenses, with: friend, in: modelContext)
    }
}


private struct FriendActivityView: View {
    let friend: Friend
    @Query(sort: \Activity.date, order: .reverse) private var activities: [Activity]

    private var friendsActivities: [Activity] {
        activities.filter { $0.friend?.persistentModelID == friend.persistentModelID }
    }

    var body: some View {
        List(friendsActivities) { activity in
            ActivityRow(activity: activity)
                .dbCardRow()
        }
        .dbScreenBackground()
        .addExpensePicksFriend(friend)
        .overlay {
            if friendsActivities.isEmpty {
                ContentUnavailableView("No Activity", systemImage: "clock.arrow.circlepath", description: Text("Changes you make will show up here."))
            }
        }
        .navigationTitle("Activity")
        .navigationBarTitleDisplayMode(.inline)
    }
}


#Preview {
    NavigationStack {
        FriendDetailView(friend: PreviewSampleData.friend)
    }
    .modelContainer(PreviewSampleData.container)
}

/// A rounded-square checkbox for picking several rows (a circle would read as a radio button).
private struct SelectionBox: View {
    let isOn: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        RoundedRectangle(cornerRadius: DBMetrics.smallRadius, style: .continuous)
            .fill(isOn ? Color.dbAccent : Color.clear)
            .strokeBorder(isOn ? Color.dbAccent : Color.dbMuted.opacity(0.6), lineWidth: 1.5)
            .frame(width: 22, height: 22)
            .overlay {
                if isOn {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .heavy))
                        .foregroundStyle(.white)
                        .transition(reduceMotion ? .opacity : .scale.combined(with: .opacity))
                }
            }
            .scaleEffect(isOn || reduceMotion ? 1 : 0.94)
            .animation(reduceMotion ? .easeInOut(duration: 0.15) : .spring(response: 0.25, dampingFraction: 0.6), value: isOn)
            .accessibilityHidden(true)
    }
}

/// A friend's expenses that aren't in any of your shared budgets with them (or in one that's gone).
func expensesOutsideSharedBudgets(_ expenses: [Expense], budgets: [SharedBudget]) -> [Expense] {
    let ids = Set(budgets.map(\.id))
    return expenses.filter { expense in
        guard let id = expense.sharedBudgetID else { return true }
        return !ids.contains(id)
    }
}

/// "No budget" under a friend's shared budgets: how many expenses sit outside them, and what's open.
private struct NoSharedBudgetRow: View {
    let expenses: [Expense]

    var body: some View {
        HStack(spacing: DBMetrics.rowSpacing) {
            Image(systemName: "tray")
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.dbMuted)
                .frame(width: 36, height: 36)
                .background(Color.dbBackground, in: RoundedRectangle.dbTile(size: 36))
            VStack(alignment: .leading, spacing: 2) {
                Text("No budget")
                    .font(.body.weight(.medium))
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(Color.dbMuted)
            }
        }
        .padding(.vertical, 2)
    }

    private var caption: String {
        let count = expenses.count == 1 ? "1 expense" : "\(expenses.count) expenses"
        return "\(count) · \(openBalanceText(expenses.filter { !$0.isSettled }.netBalance))"
    }
}

private func openBalanceText(_ balance: Decimal, capitalized: Bool = false) -> String {
    let amount = abs(balance).formatted(.currency(code: AppCurrency.code))
    if balance > 0 {
        return capitalized ? "You're owed \(amount)" : "you're owed \(amount)"
    }
    if balance < 0 {
        return capitalized ? "You owe \(amount)" : "you owe \(amount)"
    }
    return capitalized ? "All settled" : "all settled"
}

/// The expenses with a friend that aren't in a shared budget: open first, settled behind a button.
struct FriendNoBudgetView: View {
    let friend: Friend
    @Query(sort: \Expense.date, order: .reverse) private var expenses: [Expense]
    @Environment(\.modelContext) private var modelContext
    @State private var showsSettled = false
    @State private var viewingExpense: Expense?
    private var sharedBudgets = SharedBudgetService.shared

    init(friend: Friend) {
        self.friend = friend
    }

    private var outside: [Expense] {
        let friendsExpenses = expenses.filter { $0.friend?.persistentModelID == friend.persistentModelID }
        return expensesOutsideSharedBudgets(friendsExpenses, budgets: sharedBudgets.budgets(for: friend))
    }

    var body: some View {
        let outside = outside
        let open = outside.filter { !$0.isSettled }
        let settled = outside.filter(\.isSettled)
        List {
            Section {
                SummaryCardShell {
                    Text("Open balance")
                        .font(.subheadline)
                        .opacity(0.8)
                    Text(openBalanceText(open.netBalance, capitalized: true))
                        .font(.title2.weight(.heavy))
                        .dbNumberStyle()
                    Text("\(open.count) open · \(settled.count) settled")
                        .font(.subheadline)
                        .opacity(0.9)
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            } footer: {
                Text("Expenses with \(friend.name) that aren't in a shared budget.")
            }

            if !open.isEmpty {
                Section {
                    ForEach(open) { expense in
                        row(expense)
                    }
                } header: {
                    SectionLabel("Open · \(open.count)")
                }
                .dbCardRow()
            }

            if !settled.isEmpty {
                Section {
                    if showsSettled {
                        ForEach(settled) { expense in
                            row(expense)
                        }
                    }
                    Button(showsSettled ? "Hide settled" : "Show \(settled.count) settled") {
                        withAnimation {
                            showsSettled.toggle()
                        }
                    }
                    .font(.body.weight(.semibold))
                } header: {
                    SectionLabel("Settled")
                }
                .dbCardRow()
            }
        }
        .dbScreenBackground()
        .contentMargins(.bottom, MainTabBar.reservedHeight, for: .scrollContent)
        .navigationTitle("No budget")
        .sheet(item: $viewingExpense) { expense in
            ExpenseDetailView(expense: expense)
        }
    }

    private func row(_ expense: Expense) -> some View {
        Button {
            viewingExpense = expense
        } label: {
            ExpenseRow(expense: expense, showsBudget: false)
        }
        .tint(.primary)
        .settleSwipeAction(for: expense, in: modelContext)
    }
}
