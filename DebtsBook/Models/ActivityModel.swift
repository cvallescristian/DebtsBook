import Foundation
import SwiftData
import SwiftUI

enum ActivityType: String, Codable {
    case created
    case updated
    case deleted
    case paid
    case settledUp
    /// Shared budget changes (migration 0023 logs them server-side): `expenseTitle` is the budget
    /// name and `amount` its limit.
    case budgetCreated
    case budgetUpdated
    case budgetDeleted
}

@Model
class Activity {
    var type: ActivityType = ActivityType.created
    var expenseTitle: String = ""
    var friendName: String?
    var amount: Decimal = 0
    var paidByMe: Bool = true
    /// Whether the device that's viewing this entry is the one that performed the action.
    /// Always true for an entry created locally; only false for one pulled from a connected
    /// friend's side, so its wording (title) can flip from "You added…" to "Ana added…".
    var performedByMe: Bool = true
    var date: Date = Date()
    var remoteID: UUID?
    /// Changed locally since the last push (set by SyncChangeTracker).
    var isDirty: Bool = false
    /// A shared row (linked friend) whose last upload hasn't been confirmed by the server, for example
    /// made offline. Retried on every sync; until then a pull neither deletes nor overwrites it.
    var needsSharedPush: Bool = false

    @Relationship(deleteRule: .nullify)
    var expense: Expense?

    @Relationship(deleteRule: .nullify)
    var friend: Friend?

    init(type: ActivityType, expenseTitle: String, friendName: String? = nil, amount: Decimal, paidByMe: Bool, performedByMe: Bool = true, expense: Expense? = nil, friend: Friend? = nil, date: Date = Date()) {
        self.type = type
        self.expenseTitle = expenseTitle
        self.friendName = friendName
        self.amount = amount
        self.paidByMe = paidByMe
        self.performedByMe = performedByMe
        self.expense = expense
        self.friend = friend
        self.date = date
    }

    var icon: String {
        switch type {
        case .created: return "doc.text.fill"
        case .updated: return "pencil.circle.fill"
        case .deleted: return "trash.fill"
        case .paid, .settledUp: return "banknote.fill"
        case .budgetCreated, .budgetUpdated: return "chart.pie.fill"
        case .budgetDeleted: return "trash.fill"
        }
    }

    var title: String {
        let actorName = friendName ?? "Your friend"
        switch type {
        case .created:
            guard let friendName else { return "You added \u{201C}\(expenseTitle)\u{201D}." }
            return performedByMe
                ? "You added \u{201C}\(expenseTitle)\u{201D} with \(friendName)."
                : "\(actorName) added \u{201C}\(expenseTitle)\u{201D} with you."
        case .updated:
            guard let friendName else { return "You updated \u{201C}\(expenseTitle)\u{201D}." }
            return performedByMe
                ? "You updated \u{201C}\(expenseTitle)\u{201D} with \(friendName)."
                : "\(actorName) updated \u{201C}\(expenseTitle)\u{201D} with you."
        case .deleted:
            guard let friendName else { return "You deleted \u{201C}\(expenseTitle)\u{201D}." }
            return performedByMe
                ? "You deleted \u{201C}\(expenseTitle)\u{201D} with \(friendName)."
                : "\(actorName) deleted \u{201C}\(expenseTitle)\u{201D} with you."
        case .paid: return paidByMe ? "\(friendName ?? "Friend") paid you." : "You paid \(friendName ?? "friend")."
        case .settledUp:
            return performedByMe ? "You settled up with \(actorName)." : "\(actorName) settled up with you."
        case .budgetCreated:
            return performedByMe
                ? "You shared the budget \u{201C}\(expenseTitle)\u{201D} with \(actorName)."
                : "\(actorName) shared the budget \u{201C}\(expenseTitle)\u{201D} with you."
        case .budgetUpdated:
            return performedByMe
                ? "You changed the shared budget \u{201C}\(expenseTitle)\u{201D}."
                : "\(actorName) changed the shared budget \u{201C}\(expenseTitle)\u{201D}."
        case .budgetDeleted:
            return performedByMe
                ? "You deleted the shared budget \u{201C}\(expenseTitle)\u{201D}."
                : "\(actorName) deleted the shared budget \u{201C}\(expenseTitle)\u{201D}."
        }
    }

    var resultText: String? {
        let formattedAmount = amount.formatted(.currency(code: AppCurrency.code))
        switch type {
        case .created, .updated:
            guard let friendName else { return "You spent \(formattedAmount)." }
            return paidByMe ? "\(friendName) owes you +\(formattedAmount)" : "You owe \(friendName) −\(formattedAmount)"
        case .paid:
            return paidByMe ? "\(friendName ?? "Friend") paid you \(formattedAmount)." : "You paid \(formattedAmount)."
        case .settledUp:
            return "All settled up."
        case .deleted, .budgetDeleted:
            return nil
        case .budgetCreated, .budgetUpdated:
            // The server logs 0 for a budget without a limit.
            return amount > 0 ? "Limit \(formattedAmount)." : "No limit."
        }
    }

    var resultColor: Color {
        switch type {
        case .deleted, .budgetDeleted, .budgetCreated, .budgetUpdated:
            return .secondary
        case .paid, .settledUp:
            return .dbPositive
        case .created, .updated:
            guard friendName != nil else { return .secondary }
            return paidByMe ? .dbPositive : .dbNegative
        }
    }
}
