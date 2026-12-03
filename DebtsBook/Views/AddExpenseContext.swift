import SwiftUI

/// What the tab bar's Add Expense button should pre-fill. Screens claim a friend while shown;
/// the newest claim wins, so a friend's pushed pages can claim before their details page releases.
@Observable
final class AddExpenseContext {
    private var claims: [(id: UUID, friend: Friend)] = []

    var friend: Friend? {
        claims.last?.friend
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

extension View {
    /// While shown, the tab bar's Add Expense button opens with this friend picked.
    func addExpensePicksFriend(_ friend: Friend) -> some View {
        modifier(AddExpenseFriendClaim(friend: friend))
    }
}
