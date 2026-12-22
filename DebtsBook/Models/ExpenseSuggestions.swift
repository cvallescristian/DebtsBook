import Foundation
import SwiftData

/// An expense you add often, learned from your history: the title as you last wrote it, plus the amount,
/// budget, friend and split you usually use with it.
struct ExpenseSuggestion: Identifiable {
    let title: String
    let amount: Decimal
    let group: ExpenseGroup?
    /// The label you usually give it in that budget.
    var label: BudgetLabel?
    let friend: Friend?
    let paidByMe: Bool
    let splitType: SplitType
    let count: Int
    let lastUsed: Date
    var id: String { ExpenseSuggestions.normalize(title) }
}

/// Learns suggestions from past expenses, on the device only.
enum ExpenseSuggestions {
    /// "  Starbucks   Reserve " and "starbucks reserve" are the same title.
    static func normalize(_ title: String) -> String {
        title.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Titles used at least `minimumCount` times, most frequent first, then most recent.
    static func learn(from expenses: [Expense], minimumCount: Int = 2) -> [ExpenseSuggestion] {
        let byTitle = Dictionary(grouping: expenses.filter { !normalize($0.title).isEmpty }) { normalize($0.title) }
        let suggestions = byTitle.values.compactMap { uses -> ExpenseSuggestion? in
            guard uses.count >= minimumCount else { return nil }
            return suggestion(from: uses)
        }
        return suggestions.sorted { lhs, rhs in
            if lhs.count != rhs.count {
                return lhs.count > rhs.count
            }
            return lhs.lastUsed > rhs.lastUsed
        }
    }

    /// How you usually log a payment from `merchant`. Expenses logged from that same Wallet merchant come
    /// first, whatever you renamed them to; otherwise every past expense with that exact title (ignoring
    /// case and spacing). One past use is enough: a card payment from a shop you logged once is likely the
    /// same again. The suggestion's title is the name you last gave it.
    static func usual(for merchant: String, in expenses: [Expense]) -> ExpenseSuggestion? {
        let key = normalize(merchant)
        guard !key.isEmpty else { return nil }
        let fromMerchant = expenses.filter { normalize($0.sourceMerchant ?? "") == key }
        if !fromMerchant.isEmpty {
            return suggestion(from: fromMerchant)
        }
        return suggestion(from: expenses.filter { normalize($0.title) == key })
    }

    private static func suggestion(from uses: [Expense]) -> ExpenseSuggestion? {
        let newestFirst = uses.sorted { $0.date > $1.date }
        guard let latest = newestFirst.first else { return nil }
        let group = usualGroup(newestFirst)
        return ExpenseSuggestion(
            title: latest.title.trimmingCharacters(in: .whitespaces),
            amount: usualAmount(newestFirst),
            group: group,
            label: usualLabel(newestFirst, in: group),
            friend: latest.friend,
            paidByMe: latest.paidByMe,
            splitType: latest.splitType,
            count: uses.count,
            lastUsed: latest.date
        )
    }

    /// Suggestions whose title starts with the query (or has a word starting with it), at least 2 letters typed.
    static func matching(_ query: String, in suggestions: [ExpenseSuggestion], limit: Int = 3) -> [ExpenseSuggestion] {
        let query = normalize(query)
        guard query.count >= 2 else { return [] }
        let hits = suggestions.filter { suggestion in
            let title = normalize(suggestion.title)
            guard title != query else { return false }
            return title.hasPrefix(query) || title.split(separator: " ").contains { $0.hasPrefix(query) }
        }
        return Array(hits.prefix(limit))
    }

    /// The most common amount; the latest when every amount is different.
    private static func usualAmount(_ newestFirst: [Expense]) -> Decimal {
        let counts = Dictionary(grouping: newestFirst, by: \.amount).mapValues(\.count)
        guard let top = counts.values.max(), top > 1 else { return newestFirst[0].amount }
        // Among equally common amounts, prefer the most recently used.
        return newestFirst.first { counts[$0.amount] == top }?.amount ?? newestFirst[0].amount
    }

    /// The most common budget, ignoring uses without one; ties go to the most recent.
    private static func usualGroup(_ newestFirst: [Expense]) -> ExpenseGroup? {
        let grouped = newestFirst.compactMap(\.group)
        guard !grouped.isEmpty else { return nil }
        let counts = Dictionary(grouping: grouped, by: \.persistentModelID).mapValues(\.count)
        let top = counts.values.max() ?? 0
        return grouped.first { counts[$0.persistentModelID] == top }
    }

    /// The most used label among uses in `group`, newest first on a tie.
    private static func usualLabel(_ newestFirst: [Expense], in group: ExpenseGroup?) -> BudgetLabel? {
        guard let group else { return nil }
        let labelled = newestFirst.compactMap { expense -> BudgetLabel? in
            guard expense.group?.persistentModelID == group.persistentModelID else { return nil }
            return expense.label
        }
        guard !labelled.isEmpty else { return nil }
        let counts = Dictionary(grouping: labelled, by: \.persistentModelID).mapValues(\.count)
        let top = counts.values.max() ?? 0
        return labelled.first { counts[$0.persistentModelID] == top }
    }
}
