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
    /// For a custom split: what the person who didn't pay owes, as typed.
    var customOwedText = ""
    /// A budget shared with the picked friend (SharedBudget.id), if any.
    var sharedBudgetID: UUID?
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
        customOwedText = expense.customOwedAmount.map(Self.text(for:)) ?? ""
        comment = expense.comment ?? ""
        sharedBudgetID = expense.sharedBudgetID
    }

    /// The shared budget to save: only for a connected friend, and only one shared with them.
    func sharedBudgetToSave(for friend: Friend?) -> UUID? {
        guard !isPersonal, let friend, let sharedBudgetID else { return nil }
        return SharedBudgetService.shared.budgets(for: friend).contains { $0.id == sharedBudgetID } ? sharedBudgetID : nil
    }

    var amount: Decimal? {
        guard let value = Self.parse(amountText), value > 0 else { return nil }
        return value
    }

    /// The custom amount owed, when the split is custom and it fits within the amount.
    var customOwed: Decimal? {
        guard splitType == .custom, let owed = Self.parse(customOwedText), owed >= 0 else { return nil }
        if let amount, owed > amount {
            return nil
        }
        return owed
    }

    static func parse(_ text: String) -> Decimal? {
        let cleaned = text.filter { $0.isNumber || $0 == "." || $0 == "," }.replacingOccurrences(of: ",", with: ".")
        return Decimal(string: cleaned)
    }

    var trimmedTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var trimmedComment: String? {
        let trimmed = comment.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    var isValid: Bool {
        guard !trimmedTitle.isEmpty, amount != nil else { return false }
        if isPersonal {
            return true
        }
        return friendID != nil && (splitType != .custom || customOwed != nil)
    }

    var sharedShare: Decimal {
        Expense.myShare(of: amount ?? 0, splitType: splitType, paidByMe: paidByMe, customOwed: customOwed)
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
        if let friend = suggestion.friend, AuthService.shared.isSignedIn {
            isPersonal = false
            friendID = friend.persistentModelID
            paidByMe = suggestion.paidByMe
            // A custom amount belongs to that one expense, so suggestions fall back to an equal split.
            splitType = suggestion.splitType == .custom ? .equally : suggestion.splitType
        } else {
            isPersonal = true
        }
        filledFrom = suggestion.title
    }

    static func text(for amount: Decimal) -> String {
        amount.formatted(.number.precision(.fractionLength(0...2)).grouping(.never))
    }
}
