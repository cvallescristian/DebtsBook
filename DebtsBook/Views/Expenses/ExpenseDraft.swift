import SwiftUI
import SwiftData

/// The values being entered in New / Edit Expense, shared by both screens.
@Observable
final class ExpenseDraft {
    var title = ""
    /// Typed text, so the Add button reacts on every keystroke.
    var amountText = ""
    var date = Date()
    var isPersonal = true
    var friendID: PersistentIdentifier?
    var groupID: PersistentIdentifier?
    var paidByMe = true
    var splitType: SplitType = .equally
    var comment = ""
    /// The suggestion the fields were filled from, for the "Filled from your usual …" hint.
    var filledFrom: String?

    init() {}

    init(expense: Expense) {
        title = expense.title
        amountText = Self.text(for: expense.amount)
        date = expense.date
        isPersonal = expense.isPersonal
        friendID = expense.friend?.persistentModelID
        groupID = expense.group?.persistentModelID
        paidByMe = expense.paidByMe
        splitType = expense.splitType
        comment = expense.comment ?? ""
    }

    var amount: Decimal? {
        let cleaned = amountText.filter { $0.isNumber || $0 == "." || $0 == "," }.replacingOccurrences(of: ",", with: ".")
        guard let value = Decimal(string: cleaned), value > 0 else { return nil }
        return value
    }

    var trimmedTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var trimmedComment: String? {
        let trimmed = comment.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    var isValid: Bool {
        !trimmedTitle.isEmpty && amount != nil && (isPersonal || friendID != nil)
    }

    var sharedShare: Decimal {
        Expense.myShare(of: amount ?? 0, splitType: splitType, paidByMe: paidByMe)
    }

    /// What this expense would add to the budgets, or nil if it doesn't count there.
    var spendingAmount: Decimal? {
        guard let amount else { return nil }
        if isPersonal {
            return amount
        }
        guard groupID != nil, sharedShare > 0 else { return nil }
        return sharedShare
    }

    func apply(_ suggestion: ExpenseSuggestion) {
        title = suggestion.title
        amountText = Self.text(for: suggestion.amount)
        groupID = suggestion.group?.persistentModelID
        if let friend = suggestion.friend {
            isPersonal = false
            friendID = friend.persistentModelID
            paidByMe = suggestion.paidByMe
            splitType = suggestion.splitType
        } else {
            isPersonal = true
        }
        filledFrom = suggestion.title
    }

    static func text(for amount: Decimal) -> String {
        amount.formatted(.number.precision(.fractionLength(0...2)).grouping(.never))
    }
}
