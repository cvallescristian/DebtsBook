import Foundation
import Observation

/// Where tapping a push notification takes you, built from the keys notify-activity adds to the payload.
nonisolated enum NotificationRoute: Equatable {
    case expense(remoteID: UUID)
    case friends
    /// The friend's page, found by their connection. Shared budgets live there too.
    case friend(connectionID: UUID)
    case friendRequests
    case activity

    init(userInfo: [AnyHashable: Any]) {
        let type = userInfo["type"] as? String
        let expenseID = (userInfo["expense_id"] as? String).flatMap(UUID.init(uuidString:))
        let connectionID = (userInfo["connection_id"] as? String).flatMap(UUID.init(uuidString:))
        switch type {
        case "created", "updated", "paid":
            if let expenseID {
                self = .expense(remoteID: expenseID)
            } else {
                self = .activity
            }
        case "settledUp", "reminder":
            if let connectionID {
                self = .friend(connectionID: connectionID)
            } else {
                self = .friends
            }
        case "budgetCreated", "budgetUpdated", "budgetDeleted":
            if let connectionID {
                self = .friend(connectionID: connectionID)
            } else {
                self = .activity
            }
        case "friendRequest":
            // Opens the requests sheet: accepting is always an explicit tap there.
            self = .friendRequests
        default:
            // "deleted" has no expense left to open; unknown types fall back to the log too.
            self = .activity
        }
    }
}

@Observable
final class NotificationRouter {
    static let shared = NotificationRouter()

    /// Set when a notification is tapped, cleared by MainTabView once it has navigated.
    var pendingRoute: NotificationRoute?
    /// A friend page the Friends tab should open, cleared by FriendView once it has.
    var friendToOpen: Friend?

    private init() {}
}
