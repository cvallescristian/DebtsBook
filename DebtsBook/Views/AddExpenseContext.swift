import SwiftUI
import SwiftData

/// What the tab bar's Add Expense button should pre-fill. Screens claim a friend while shown;
/// the newest claim wins, so a friend's pushed pages can claim before their details page releases.
@Observable
final class AddExpenseContext {
    private var claims: [(id: UUID, friend: Friend)] = []
    private var groupClaims: [(id: UUID, group: ExpenseGroup)] = []

    var friend: Friend? {
        claims.last?.friend
    }

    /// The budget a screen wants new expenses in (e.g. All expenses filtered to it).
    var group: ExpenseGroup? {
        groupClaims.last?.group
    }

    func claim(_ group: ExpenseGroup, id: UUID) {
        groupClaims.removeAll { $0.id == id }
        groupClaims.append((id, group))
    }

    func releaseGroup(id: UUID) {
        groupClaims.removeAll { $0.id == id }
    }

    func claim(_ friend: Friend, id: UUID) {
        claims.removeAll { $0.id == id }
        claims.append((id, friend))
    }

    func release(id: UUID) {
        claims.removeAll { $0.id == id }
    }
}

private struct AddExpenseFriendClaim: ViewModifier {
    let friend: Friend
    @Environment(AddExpenseContext.self) private var context: AddExpenseContext?
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onAppear {
                context?.claim(friend, id: id)
            }
            .onDisappear {
                context?.release(id: id)
            }
    }
}

private struct AddExpenseGroupClaim: ViewModifier {
    let group: ExpenseGroup?
    @Environment(AddExpenseContext.self) private var context: AddExpenseContext?
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onAppear(perform: update)
            .onChange(of: group?.persistentModelID) { update() }
            .onDisappear {
                context?.releaseGroup(id: id)
            }
    }

    private func update() {
        if let group {
            context?.claim(group, id: id)
        } else {
            context?.releaseGroup(id: id)
        }
    }
}

extension View {
    /// While shown, the tab bar's Add Expense button opens as a personal expense in this budget.
    func addExpensePicksGroup(_ group: ExpenseGroup?) -> some View {
        modifier(AddExpenseGroupClaim(group: group))
    }

    /// While shown, the tab bar's Add Expense button opens with this friend picked.
    func addExpensePicksFriend(_ friend: Friend) -> some View {
        modifier(AddExpenseFriendClaim(friend: friend))
    }
}
