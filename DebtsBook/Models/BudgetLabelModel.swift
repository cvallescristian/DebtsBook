import Foundation
import SwiftData

/// Splits one budget (`ExpenseGroup`) into parts, e.g. "Free to spend" into Clothes and Fun
/// (migration 0027). An expense has at most one label, always from its own budget, so label
/// amounts add up to the budget's spending. Labels never change a budget's limit.
@Model
class BudgetLabel {
    var name: String = ""
    /// One of `GroupStyle.colorNames`.
    var colorName: String?
    var sortOrder: Int = 0
    var createdAt: Date = Date()
    var group: ExpenseGroup?
    @Relationship(deleteRule: .nullify, inverse: \Expense.label)
    var expenses: [Expense]? = []
    var remoteID: UUID?
    /// Changed locally since the last push (set by SyncChangeTracker).
    var isDirty: Bool = false

    init(name: String, colorName: String?, group: ExpenseGroup, sortOrder: Int = 0) {
        self.name = name
        self.colorName = colorName
        self.group = group
        self.sortOrder = sortOrder
        self.createdAt = Date()
    }
}

extension ExpenseGroup {
    /// This budget's labels in the order the user set.
    var sortedLabels: [BudgetLabel] {
        (labels ?? []).sorted { ($0.sortOrder, $0.createdAt) < ($1.sortOrder, $1.createdAt) }
    }
}
