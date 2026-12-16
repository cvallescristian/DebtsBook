import SwiftUI
import SwiftData

private enum FriendsRoute: Hashable {
    case activity
    case friend(Friend)
}

struct FriendView: View {

    @State private var path: [FriendsRoute] = []
    @Environment(\.tabReselectCount) private var tabReselectCount

    @State private var showingFriendNew: Bool = false
    @State private var showingRedeemInvite: Bool = false
    @State private var showingSignInRequired: Bool = false
    @State private var expandedFriend: Friend?
    @State private var showsSettled = false
    @State private var showingRequests = false
    @State private var requests = FriendRequestService.shared
    @State private var router = NotificationRouter.shared
    var authService = AuthService.shared
    @Environment(\.modelContext) private var modelContext
    @Query private var friends: [Friend]
    @Query private var expenses: [Expense]

    /// Every friend's open balance from one read of the expenses.
    private var balances: [PersistentIdentifier: Decimal] {
        var result: [PersistentIdentifier: Decimal] = [:]
        for expense in expenses where !expense.isSettled {
            if let friend = expense.friend {
                result[friend.persistentModelID, default: 0] += expense.signedAmount
            }
        }
        return result
    }

    private var overallBalance: Decimal {
        expenses.netBalance
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if authService.isSignedIn {
                    friendsList
                } else {
                    signedOutFriends
                }
            }
            .navigationDestination(for: FriendsRoute.self) { route in
                switch route {
                case .activity:
                    ActivityView()
                case .friend(let friend):
                    FriendDetailView(friend: friend)
                }
            }
            .onChange(of: tabReselectCount) {
                path.removeAll()
            }
            // Runs on appear too: a tap that cold-launches the app sets the friend before this tab exists.
            .task(id: router.friendToOpen?.persistentModelID) {
                guard let friend = router.friendToOpen else { return }
                router.friendToOpen = nil
                path = [.friend(friend)]
            }
            .navigationTitle("Friends")
            .toolbar {
                if authService.isSignedIn {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        if authService.isSignedIn {
                            showingRedeemInvite = true
                        } else {
                            showingSignInRequired = true
                        }
                    } label: {
                        Image(systemName: "link.circle")
                    }
                }
                ToolbarItemGroup(placement: .confirmationAction) {
                    NavigationLink(value: FriendsRoute.activity) {
                        Image(systemName: "clock.arrow.circlepath")
                    }
                    .accessibilityLabel("Activity")

                    Button {
                        showingFriendNew = true
                    } label: {
                        Image(systemName: "person.badge.plus")
                    }
                    .accessibilityLabel("Add Friend")
                }
                }
            }
            .sheet(isPresented: $showingFriendNew) {
                FriendNewView()
            }
            .sheet(isPresented: $showingRedeemInvite) {
                RedeemInviteView()
            }
            .sheet(isPresented: $showingSignInRequired) {
                SignInRequiredView()
            }
        }
        .expandedAvatar($expandedFriend)
    }

    /// Friends need an account: signed out, the tab only invites you to sign in.
    private var signedOutFriends: some View {
        ScrollView {
            VStack(spacing: 14) {
                IconTile(systemName: "person.2.fill")
                Text("Split costs with friends")
                    .font(.title2.weight(.bold))
                Text("Sign in to add friends, share expenses and send reminders. Your own expenses work without an account.")
                    .font(.body)
                    .foregroundStyle(Color.dbMuted)
                    .multilineTextAlignment(.center)
                Button {
                    showingSignInRequired = true
                } label: {
                    Label("Sign In", systemImage: "person.crop.circle")
                        .labelStyle(.titleAndIcon)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding(.top, 6)
            }
            .padding(24)
            .frame(maxWidth: .infinity)
            .background(Color.dbSurface, in: RoundedRectangle(cornerRadius: DBMetrics.cardRadius, style: .continuous))
            .padding(.horizontal, 16)
            .padding(.top, 24)
        }
        .background(Color.dbBackground)
        .accessibilityIdentifier("friendsSignedOut")
    }

    /// Friends with something open first (largest first), then settled ones by name.
    private func orderedFriends(_ balances: [PersistentIdentifier: Decimal]) -> [Friend] {
        friends.sorted { lhs, rhs in
            let left = abs(balances[lhs.persistentModelID] ?? 0)
            let right = abs(balances[rhs.persistentModelID] ?? 0)
            if (left > 0) != (right > 0) {
                return left > 0
            }
            if left != right {
                return left > right
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    private func owedToYou(_ balances: [PersistentIdentifier: Decimal]) -> Decimal {
        friends.compactMap { balances[$0.persistentModelID] }.filter { $0 > 0 }.reduce(0, +)
    }

    private func youOwe(_ balances: [PersistentIdentifier: Decimal]) -> Decimal {
        -friends.compactMap { balances[$0.persistentModelID] }.filter { $0 < 0 }.reduce(0, +)
    }

    private var sharedExpenses: [Expense] {
        expenses
            .filter { $0.friend != nil && (showsSettled || !$0.isSettled) }
            .sorted { $0.date > $1.date }
    }

    private var settledCount: Int {
        expenses.filter { $0.friend != nil && $0.isSettled }.count
    }

    /// Newest first, in buckets: This week, Last week, Earlier this month, then each older month.
    private var activitySections: [(title: String, expenses: [Expense])] {
        let calendar = Calendar.current
        let thisWeek = BudgetPeriod.week.dateInterval()
        let lastWeek = BudgetPeriod.week.dateInterval(offset: -1)
        let thisMonth = BudgetPeriod.month.dateInterval()
        var result: [(title: String, expenses: [Expense])] = []
        for expense in sharedExpenses {
            let title: String
            if thisWeek.contains(expense.date) || expense.date >= thisWeek.end {
                title = "This week"
            } else if lastWeek.contains(expense.date) {
                title = "Last week"
            } else if thisMonth.contains(expense.date) {
                title = "Earlier this month"
            } else {
                let start = calendar.dateInterval(of: .month, for: expense.date)?.start ?? expense.date
                title = start.formatted(.dateTime.month(.wide).year())
            }
            if result.last?.title == title {
                result[result.count - 1].expenses.append(expense)
            } else {
                result.append((title, [expense]))
            }
        }
        return result
    }

    private var friendsList: some View {
        let balances = balances
        return List {
            if !requests.incoming.isEmpty {
                Section {
                    Button {
                        showingRequests = true
                    } label: {
                        HStack {
                            Label(requests.incoming.count == 1 ? "1 friend request" : "\(requests.incoming.count) friend requests", systemImage: "person.badge.plus")
                            Spacer()
                            Image(systemName: "chevron.right")
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                        .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 4, trailing: 0))
                    .listRowBackground(Color.clear)
                    .accessibilityIdentifier("friendRequestsBanner")
                }
            }
            if friends.isEmpty {
                emptyState
            } else {
                Section {
                    OverallBalanceCard(total: overallBalance, owedToYou: owedToYou(balances), youOwe: youOwe(balances))
                    peopleStrip(balances)
                }
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 8, trailing: 0))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

                ForEach(Array(activitySections.enumerated()), id: \.element.title) { index, section in
                    Section {
                        ForEach(section.expenses) { expense in
                            // A sync can briefly leave an expense without its friend; skip it rather than crash.
                            if let friend = expense.friend {
                                NavigationLink(value: FriendsRoute.friend(friend)) {
                                    SharedExpenseRow(expense: expense)
                                }
                            }
                        }
                    } header: {
                        HStack {
                            SectionLabel(section.title)
                            Spacer()
                            if index == 0 {
                                settledToggle
                            }
                        }
                    }
                    .dbCardRow()
                }
                if activitySections.isEmpty {
                    Section {
                        Text(settledCount > 0 ? "Everything is settled." : "Add an expense with a friend and it shows up here.")
                            .font(.subheadline)
                            .foregroundStyle(Color.dbMuted)
                    } header: {
                        HStack {
                            SectionLabel("Recent")
                            Spacer()
                            settledToggle
                        }
                    }
                    .dbCardRow()
                }
            }
        }
        .dbScreenBackground()
        .refreshable {
            await SyncCoordinator.syncAll(into: modelContext)
            await requests.refresh()
            await ProfileService.shared.refresh()
        }
        .task(id: authService.syncUserID) {
            await requests.refresh()
        }
        .sheet(isPresented: $showingRequests) {
            FriendRequestsSheet()
        }
    }

    @ViewBuilder
    private var settledToggle: some View {
        if settledCount > 0 {
            Button(showsSettled ? "Hide settled" : "Show settled (\(settledCount))") {
                withAnimation {
                    showsSettled.toggle()
                }
            }
            .font(.subheadline.weight(.semibold))
            .textCase(nil)
        }
    }

    private func peopleStrip(_ balances: [PersistentIdentifier: Decimal]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 12) {
                ForEach(orderedFriends(balances)) { friend in
                    NavigationLink(value: FriendsRoute.friend(friend)) {
                        FriendTile(friend: friend, balance: balances[friend.persistentModelID] ?? 0)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("friendTile")
                }
                Button {
                    showingFriendNew = true
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: "plus")
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(.tint)
                            .frame(width: 60, height: 60)
                            .background(Color.dbSurface, in: RoundedRectangle.dbTile(size: 60))
                        Text("Add")
                            .font(.footnote.weight(.semibold))
                    }
                    .frame(width: 68)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add friend")
            }
            .padding(.vertical, 4)
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        Section {
            Button {
                showingFriendNew = true
            } label: {
                SummaryCardShell {
                    Text("Split costs with friends")
                        .font(.subheadline)
                        .opacity(0.85)
                    Text("Know who owes what, without the awkward maths")
                        .font(.title2.weight(.black))
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Add your first friend")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(.white, in: Capsule())
                        .foregroundStyle(Color.dbBrand)
                        .padding(.top, 4)
                }
            }
            .buttonStyle(.plain)
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
        }
        Section {
            Button {
                if authService.isSignedIn {
                    showingRedeemInvite = true
                } else {
                    showingSignInRequired = true
                }
            } label: {
                HStack {
                    Label("Got an invite code?", systemImage: "ticket")
                        .foregroundStyle(Color.dbInk)
                    Spacer()
                    Text("Redeem")
                        .fontWeight(.semibold)
                }
            }
        }
        .dbCardRow()
        Section {
            HowItWorksRow(number: 1, title: "Add a friend", detail: "Just a name is enough to start.")
            HowItWorksRow(number: 2, title: "Add what you share", detail: "Dinners, rent, trips. Pick who paid and how to split.")
            HowItWorksRow(number: 3, title: "Connect (optional)", detail: "Invite them and you both see the same list, live.")
        } header: {
            SectionLabel("How it works")
        }
        .dbCardRow()
    }
}

/// Small brand card: overall balance, with owed to you and you owe on the right.
private struct OverallBalanceCard: View {
    let total: Decimal
    let owedToYou: Decimal
    let youOwe: Decimal

    var body: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Overall")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.dbMuted)
                Text(total, format: .currency(code: AppCurrency.code).sign(strategy: .always(showZero: false)))
                    .font(.title.weight(.black))
                    .dbNumberStyle()
                    .foregroundStyle(BalanceCard<EmptyView>.color(for: total))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text("Owed to you \(owedToYou.formatted(.currency(code: AppCurrency.code)))")
                    .foregroundStyle(owedToYou > 0 ? Color.dbPositive : Color.dbMuted)
                Text("You owe \(youOwe.formatted(.currency(code: AppCurrency.code)))")
                    .foregroundStyle(youOwe > 0 ? Color.dbNegative : Color.dbMuted)
            }
            .font(.caption.weight(.semibold))
            .monospacedDigit()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Color.dbSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
        .padding(.bottom, 8)
    }
}

private struct FriendTile: View {
    let friend: Friend
    let balance: Decimal

    var body: some View {
        VStack(spacing: 3) {
            FriendAvatar(name: friend.name, photoData: friend.displayPhoto, iconName: friend.iconName, size: 60)
                .overlay(alignment: .bottomTrailing) {
                    if friend.linkedUserID != nil {
                        Circle()
                            .fill(Color.dbPositive)
                            .frame(width: 14, height: 14)
                            .overlay(Circle().strokeBorder(Color.dbBackground, lineWidth: 2.5))
                            .offset(x: 3, y: 3)
                            .accessibilityLabel("Connected")
                    }
                }
            Text(friend.name)
                .font(.footnote.weight(.semibold))
                .lineLimit(1)
            if balance == 0 {
                Text("settled")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color.dbMuted)
            } else {
                // Compact so it fits under the avatar: "+$1.3K".
                Text(balance, format: .currency(code: AppCurrency.code).notation(.compactName).sign(strategy: .always()))
                    .font(.caption.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(balance > 0 ? Color.dbPositive : Color.dbNegative)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .frame(width: 72)
    }
}

private struct SharedExpenseRow: View {
    let expense: Expense

    var body: some View {
        // A delete can redraw this row before the list drops it; reading a deleted expense traps.
        if expense.isDeleted || expense.modelContext == nil {
            EmptyView()
        } else {
            row
        }
    }

    private var row: some View {
        HStack(spacing: DBMetrics.rowSpacing) {
            if let friend = expense.friend {
                FriendAvatar(name: friend.name, photoData: friend.displayPhoto, iconName: friend.iconName, size: 34)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(expense.title)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(Color.dbMuted)
            }
            Spacer()
            AmountText(amount: expense.signedAmount, tone: tone, showsSign: true)
        }
        .opacity(expense.isSettled ? 0.55 : 1)
    }

    private var tone: AmountText.Tone {
        if expense.isSettled {
            return .neutral
        }
        return expense.paidByMe ? .positive : .negative
    }

    private var subtitle: String {
        let date = expense.date.formatted(.dateTime.day().month(.abbreviated))
        let name = expense.friend?.name ?? ""
        return expense.isSettled ? "\(name) · \(date) · Settled" : "\(name) · \(date)"
    }
}

private struct HowItWorksRow: View {
    let number: Int
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: DBMetrics.rowSpacing) {
            Text("\(number)")
                .font(.subheadline.weight(.heavy))
                .foregroundStyle(.tint)
                .frame(width: 30, height: 30)
                .background(Color.dbBrandTint, in: RoundedRectangle.dbTile(size: 30))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body.weight(.semibold))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(Color.dbMuted)
            }
        }
        .padding(.vertical, 2)
    }
}

#Preview {
    FriendView()
        .modelContainer(PreviewSampleData.container)
}
