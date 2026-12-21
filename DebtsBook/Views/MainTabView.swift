import SwiftUI
import SwiftData

enum MainTab: Hashable {
    case friends, expenses, settings
}

struct MainTabView: View {

    @Environment(\.modelContext) private var modelContext
    @Query private var pendingExpenses: [PendingExpense]
    @Query private var expenses: [Expense]
    @Query private var friends: [Friend]
    @State private var selectedTab: MainTab = .expenses
    @State private var router = NotificationRouter.shared
    @State private var notifiedExpense: Expense?
    @State private var showingExpensesActivity = false
    @State private var showingExpenseNew = false
    @State private var showingFriendRequests = false
    @State private var friendRequests = FriendRequestService.shared
    @State private var addExpenseContext = AddExpenseContext()
    /// Bumped when the selected tab is tapped again; pages pushed from that tab's first screen close themselves.
    @State private var tabResets: [MainTab: Int] = [:]

    private var expensesBadge: Int {
        pendingExpenses.count + expenses.filter(\.needsCategorizing).count
    }

    var body: some View {
        // The system bar can't show a separate Add Expense circle, so it's hidden for MainTabBar.
        // Content margins reach every list in a tab, pushed pages included, so rows scroll clear of the bar.
        TabView(selection: $selectedTab) {
            Tab(value: MainTab.friends) {
                FriendView()
                    .environment(\.tabReselectCount, tabResets[.friends, default: 0])
                    .toolbarVisibility(.hidden, for: .tabBar)
                    .contentMargins(.bottom, MainTabBar.reservedHeight, for: .scrollContent)
            }
            Tab(value: MainTab.expenses) {
                ExpensesView(showingActivity: $showingExpensesActivity)
                    .environment(\.tabReselectCount, tabResets[.expenses, default: 0])
                    .toolbarVisibility(.hidden, for: .tabBar)
                    .contentMargins(.bottom, MainTabBar.reservedHeight, for: .scrollContent)
            }
            Tab(value: MainTab.settings) {
                SettingsView()
                    .environment(\.tabReselectCount, tabResets[.settings, default: 0])
                    .toolbarVisibility(.hidden, for: .tabBar)
                    .contentMargins(.bottom, MainTabBar.reservedHeight, for: .scrollContent)
            }
        }
        .overlay(alignment: .bottom) {
            // Sits partly in the home-indicator area, like the system bar. Phones without one
            // (no bottom inset) keep it where it is, so it never goes off the screen.
            GeometryReader { proxy in
                MainTabBar(selection: $selectedTab, expensesBadge: expensesBadge, friendsBadge: friendRequests.incoming.count, onReselect: resetTab) {
                    showingExpenseNew = true
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .offset(y: min(MainTabBar.lowering, proxy.safeAreaInsets.bottom))
            }
        }
        .environment(addExpenseContext)
        .sheet(isPresented: $showingExpenseNew) {
            newExpenseView
        }
        .sheet(item: $notifiedExpense) { expense in
            ExpenseDetailView(expense: expense)
        }
        .sheet(isPresented: $showingFriendRequests) {
            FriendRequestsSheet()
        }
        // Keyed on the sync user, which only exists once the account is confirmed after launch.
        .task(id: AuthService.shared.syncUserID) {
            await friendRequests.refresh()
            await ProfileService.shared.refresh()
            await SharedBudgetService.shared.refresh()
        }
        // A tap that cold-launches the app lands before this view exists, hence the initial run.
        .task(id: router.pendingRoute) {
            guard let route = router.pendingRoute else { return }
            router.pendingRoute = nil
            // Clearing the route restarts this task and cancels it, which would cancel open()'s
            // network calls too, so it runs on its own.
            Task { await open(route) }
        }
    }

    @ViewBuilder
    private var newExpenseView: some View {
        if selectedTab == .expenses, let group = addExpenseContext.group {
            ExpenseNewView(group: group)
        } else if selectedTab != .friends || friends.isEmpty {
            ExpenseNewView()
        } else if let friend = addExpenseContext.friend {
            ExpenseNewView(friend: friend)
        } else {
            ExpenseNewView(startsWithFriend: true)
        }
    }

    private func open(_ route: NotificationRoute) async {
        switch route {
        case .friends:
            selectedTab = .friends
        case .friend(let connectionID):
            selectedTab = .friends
            if friend(connectionID: connectionID) == nil {
                await SyncCoordinator.syncAll(into: modelContext)
            }
            router.friendToOpen = friend(connectionID: connectionID)
        case .friendRequests:
            selectedTab = .friends
            await friendRequests.refresh()
            showingFriendRequests = true
        case .activity:
            openActivity()
        case .pendingReview:
            selectedTab = .expenses
            router.opensReview = true
        case .expense(let remoteID):
            if let expense = expense(remoteID: remoteID) {
                notifiedExpense = expense
                return
            }
            // The push can arrive before this device has pulled the change.
            await SyncCoordinator.syncAll(into: modelContext)
            if let expense = expense(remoteID: remoteID) {
                notifiedExpense = expense
            } else {
                openActivity()
            }
        }
    }

    private func resetTab(_ tab: MainTab) {
        if tab == .expenses {
            showingExpensesActivity = false
        }
        tabResets[tab, default: 0] += 1
    }

    private func openActivity() {
        selectedTab = .expenses
        showingExpensesActivity = true
    }

    private func friend(connectionID: UUID) -> Friend? {
        let descriptor = FetchDescriptor<Friend>(predicate: #Predicate { $0.connectionID == connectionID })
        return try? modelContext.fetch(descriptor).first
    }

    private func expense(remoteID: UUID) -> Expense? {
        let descriptor = FetchDescriptor<Expense>(predicate: #Predicate { $0.remoteID == remoteID })
        return try? modelContext.fetch(descriptor).first
    }
}


#Preview {
    MainTabView()
        .modelContainer(PreviewSampleData.container)
}
