import Foundation

/// A budget two connected people plan together (migration 0023). Server-first: it lives in
/// `shared_budgets`, keyed by the connection, and is cached on the device by SharedBudgetService.
/// Shared expenses on that connection point at it through `Expense.sharedBudgetID`.
struct SharedBudget: Codable, Identifiable, Hashable {
    let id: UUID
    let connectionID: UUID
    var name: String
    /// nil: no limit, the budget only tracks what you both spend.
    var limit: Decimal?
    var period: BudgetPeriod
    /// Same choices as personal budgets (`GroupStyle`); nil falls back to defaults.
    var iconName: String?
    var colorName: String?

    var displayIconName: String {
        iconName ?? GroupStyle.defaultIconName(for: name)
    }

    var displayColorName: String {
        if let colorName, GroupStyle.colorNames.contains(colorName) {
            return colorName
        }
        return "blue"
    }

    /// How a budget's period is stored on the server.
    static func serverPeriod(_ period: BudgetPeriod) -> String {
        period.rawValue.lowercased()
    }

    static func period(fromServer value: String) -> BudgetPeriod {
        BudgetPeriod(rawValue: value.capitalized) ?? .month
    }
}

/// Where a shared budget stands in one period: the full amount of every tagged expense counts.
struct SharedBudgetStatus: Equatable {
    let interval: DateInterval
    let spent: Decimal
    let paidByMe: Decimal
    let paidByFriend: Decimal
    let limit: Decimal?

    /// nil without a limit.
    var left: Decimal? { limit.map { $0 - spent } }
    var isOver: Bool {
        guard let limit else { return false }
        return spent > limit
    }

    /// 0...1 shares for the two-colour bar: of the limit, or of what was spent when there's none
    /// (capped so they never exceed the bar).
    var myFraction: Double { fraction(paidByMe) }
    var friendFraction: Double { min(fraction(paidByFriend), 1 - myFraction) }

    private func fraction(_ amount: Decimal) -> Double {
        let whole = limit ?? spent
        guard whole > 0 else { return 0 }
        return min(1, max(0, NSDecimalNumber(decimal: amount / whole).doubleValue))
    }
}

extension SharedBudget {
    /// The expenses tagged to this budget inside the period that contains `date`, newest first.
    func expenses(in all: [Expense], containing date: Date = Date()) -> [Expense] {
        let interval = period.dateInterval(containing: date)
        return all
            .filter { $0.sharedBudgetID == id && interval.contains($0.date) }
            .sorted { $0.date > $1.date }
    }

    func status(in all: [Expense], containing date: Date = Date()) -> SharedBudgetStatus {
        let tagged = expenses(in: all, containing: date)
        let mine = tagged.filter(\.paidByMe).reduce(Decimal(0)) { $0 + $1.amount }
        let theirs = tagged.filter { !$0.paidByMe }.reduce(Decimal(0)) { $0 + $1.amount }
        return SharedBudgetStatus(
            interval: period.dateInterval(containing: date),
            spent: mine + theirs,
            paidByMe: mine,
            paidByFriend: theirs,
            limit: limit
        )
    }
}
