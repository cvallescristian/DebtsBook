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
    var authService = AuthService.shared
    @Environment(\.modelContext) private var modelContext
    @Query private var friends: [Friend]
    @Query private var expenses: [Expense]

    private func balance(for friend: Friend) -> Decimal {
        expenses
            .filter { $0.friend?.persistentModelID == friend.persistentModelID }
            .netBalance
    }

    private var overallBalance: Decimal {
        expenses.netBalance
    }

    var body: some View {
        NavigationStack(path: $path) {
            friendsList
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
            .navigationTitle("Friends")
            .toolbar {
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

    private var balanceChip: String {
        let balances = friends.map(balance(for:))
        let owedBy = balances.filter { $0 > 0 }.count
        let owing = balances.filter { $0 < 0 }.count
        var parts: [String] = []
        if owedBy > 0 {
            parts.append(owedBy == 1 ? "1 friend owes you" : "\(owedBy) friends owe you")
        }
        if owing > 0 {
            parts.append(owing == 1 ? "You owe 1 friend" : "You owe \(owing) friends")
        }
        if parts.isEmpty {
            return "All settled up"
        }
        return parts.joined(separator: " · ")
    }

    private var friendsList: some View {
        List {
            if !friends.isEmpty {
                Section {
                    SummaryCard(label: "Overall balance", amount: overallBalance, chip: balanceChip)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
            }
            Section {
                ForEach(Array(friends.enumerated()), id: \.element.persistentModelID) { index, friend in
                    NavigationLink(value: FriendsRoute.friend(friend)) {
                        VStack(spacing: 0) {
                            // The tap target sits over the row's avatar rather than inside FriendRow,
                            // so rows don't redraw (and read a just-deleted friend) on every list update.
                            FriendRow(friend: friend, balance: balance(for: friend))
                                .overlay(alignment: .leading) {
                                    Color.clear
                                        .frame(width: 44, height: 44)
                                        .contentShape(Circle())
                                        .highPriorityGesture(TapGesture().onEnded { expandedFriend = friend })
                                        .accessibilityAddTraits(.isButton)
                                        .accessibilityLabel("Show \(friend.name)'s photo")
                                }
                                .padding(.vertical, 8)
                            if index < friends.count - 1 {
                                Rectangle()
                                    .fill(Color.dbSeparator)
                                    .frame(height: 0.5)
                                    .padding(.leading, 48)
                            }
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                    .listRowSeparator(.hidden)
                    .dbCardRow()
                }
            } header: {
                if !friends.isEmpty {
                    SectionLabel("Friends")
                }
            }
        }
        .dbScreenBackground()
        .overlay {
            if friends.isEmpty {
                ContentUnavailableView("No Friends", systemImage: "person.2", description: Text("Tap \(Image(systemName: "person.badge.plus")) at the top to add your first friend."))
            }
        }
        .refreshable {
            await SyncCoordinator.syncAll(into: modelContext)
        }
    }
}


#Preview {
    FriendView()
        .modelContainer(PreviewSampleData.container)
}
