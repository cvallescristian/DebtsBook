import Foundation
import SwiftData

// One limit per group, shown in whatever period you're viewing. Saving a limit writes a converted
// `Budget` row for each period, so the stored data keeps the shape older builds and the server expect.

extension BudgetPeriod {
    /// How many weeks this period counts as when converting limits (a month is 52/12 weeks).
    var weeks: Decimal {
        switch self {
        case .week: return 1
        case .month: return Decimal(52) / Decimal(12)
        case .year: return 52
        }
    }

    /// "weekly", "monthly", "yearly" for captions like "No limit · monthly".
    var adjective: String {
        switch self {
        case .week: return "weekly"
        case .month: return "monthly"
        case .year: return "yearly"
        }
    }

    /// "wk", "mo", "yr" for tight labels like "$20.00 / wk".
    var shortName: String {
        switch self {
        case .week: return "wk"
        case .month: return "mo"
        case .year: return "yr"
        }
    }

    /// `amount` per `from` expressed per `self`, rounded to cents.
    func convert(_ amount: Decimal, from: BudgetPeriod) -> Decimal {
        guard from != self else { return amount }
        let value = amount / from.weeks * weeks
        return value.roundedToCents
    }
}

extension Decimal {
    var roundedToCents: Decimal {
        var value = self
        var result = Decimal()
        NSDecimalRound(&result, &value, 2, .plain)
        return result
    }
}

/// A group's limit for `period`: its own row if there is one, otherwise converted from another period's row.
func groupLimit(for group: ExpenseGroup, period: BudgetPeriod, budgets: [Budget]) -> Decimal? {
    let rows = budgets.filter { $0.group?.persistentModelID == group.persistentModelID }
    if let exact = rows.first(where: { $0.period == period }) {
        return exact.amount
    }
    guard let other = rows.first else { return nil }
    return period.convert(other.amount, from: other.period)
}

/// Sets one limit for `group`, typed per `period`, writing all three periods. `nil` removes the limit.
func setGroupLimit(_ amount: Decimal?, per period: BudgetPeriod, for group: ExpenseGroup, budgets: [Budget], in context: ModelContext) {
    group.fixedLimit = nil
    group.fixedStart = nil
    let rows = budgets.filter { $0.group?.persistentModelID == group.persistentModelID }
    for target in BudgetPeriod.allCases {
        let existing = rows.first { $0.period == target }
        guard let amount else {
            if let existing {
                DataStore.delete(existing, from: context)
            }
            continue
        }
        let converted = target.convert(amount, from: period)
        if let existing {
            existing.amount = converted
        } else {
            DataStore.insert(Budget(amount: converted, period: target, group: group), into: context)
        }
    }
    BudgetRhythm.set(amount == nil ? nil : period, for: group)
    DataStore.commit(context)
}

// MARK: - Limit kind

/// The one choice every budget screen offers: no limit, a limit that repeats each week, month or
/// year, or one total (a fixed budget).
enum BudgetLimitKind: String, CaseIterable, Hashable {
    case none, week, month, year, total

    var title: String {
        switch self {
        case .none: return "None"
        case .week: return "Week"
        case .month: return "Month"
        case .year: return "Year"
        case .total: return "Total"
        }
    }

    /// The repeating period, or nil for no limit and a total.
    var period: BudgetPeriod? {
        switch self {
        case .week: return .week
        case .month: return .month
        case .year: return .year
        case .none, .total: return nil
        }
    }

    init(period: BudgetPeriod) {
        switch period {
        case .week: self = .week
        case .month: self = .month
        case .year: self = .year
        }
    }

    /// The label next to the amount field: "Per month", "Total".
    var amountLabel: String {
        if let period {
            return "Per \(period.rawValue.lowercased())"
        }
        return "Total"
    }

    /// A personal budget's current kind.
    static func of(_ group: ExpenseGroup, budgets: [Budget]) -> BudgetLimitKind {
        if group.isFixedBudget {
            return .total
        }
        guard groupLimit(for: group, period: .week, budgets: budgets) != nil else { return .none }
        return BudgetLimitKind(period: BudgetRhythm.get(for: group) ?? .week)
    }

    /// A shared budget's current kind.
    static func of(_ budget: SharedBudget) -> BudgetLimitKind {
        if budget.isFixed {
            return .total
        }
        guard budget.limit != nil else { return .none }
        return BudgetLimitKind(period: budget.period)
    }
}

/// "≈ $866.67 a month · $10,400.00 a year" for a repeating amount; nil otherwise.
func budgetConversionLine(_ amount: Decimal?, kind: BudgetLimitKind) -> String? {
    guard let amount, amount > 0, let period = kind.period else { return nil }
    let parts = BudgetPeriod.allCases.filter { $0 != period }.map { other in
        "\(other.convert(amount, from: period).formatted(.currency(code: AppCurrency.code))) a \(other.rawValue.lowercased())"
    }
    return "≈ " + parts.joined(separator: " · ")
}

/// Saves a personal budget's limit of any kind.
func applyLimit(_ kind: BudgetLimitKind, amount: Decimal?, start: Date, to group: ExpenseGroup, budgets: [Budget], in context: ModelContext) {
    if kind == .total, let amount, amount > 0 {
        setFixedLimit(amount, from: start, for: group, budgets: budgets, in: context)
    } else if let period = kind.period, let amount, amount > 0 {
        setGroupLimit(amount, per: period, for: group, budgets: budgets, in: context)
    } else {
        setGroupLimit(nil, per: .week, for: group, budgets: budgets, in: context)
    }
}

// MARK: - Fixed budgets

extension ExpenseGroup {
    /// One total that never repeats (a trip, a project) instead of a weekly, monthly or yearly limit.
    var isFixedBudget: Bool { fixedLimit != nil }
}

/// Makes `group` a fixed budget: `amount` in total, counting from the start of `start`'s day.
/// Removes its weekly/monthly/yearly rows, so older builds read it as a budget with no limit.
func setFixedLimit(_ amount: Decimal, from start: Date, for group: ExpenseGroup, budgets: [Budget], in context: ModelContext) {
    for row in budgets where row.group?.persistentModelID == group.persistentModelID {
        DataStore.delete(row, from: context)
    }
    group.fixedLimit = amount
    group.fixedStart = Calendar.current.startOfDay(for: start)
    BudgetRhythm.set(nil, for: group)
    DataStore.commit(context)
}

struct FixedBudgetStatus: Identifiable {
    let group: ExpenseGroup
    let limit: Decimal
    let start: Date
    let spent: Decimal
    var id: PersistentIdentifier { group.persistentModelID }

    var left: Decimal { limit - spent }
    var isOver: Bool { left < 0 }
    var fractionUsed: Double {
        guard limit > 0 else { return 0 }
        return Double(truncating: (spent / limit) as NSDecimalNumber)
    }
}

/// The spending that counts toward a fixed budget: the group's spending from its start date on.
func fixedBudgetExpenses(for group: ExpenseGroup, in expenses: [Expense]) -> [Expense] {
    let start = group.fixedStart ?? group.createdAt
    return expenses.filter { $0.countsAsSpending && $0.group?.persistentModelID == group.persistentModelID && $0.date >= start }
}

/// Fixed budgets' spending within a period, shown on the card beside the total, never in it.
func fixedBudgetSpending(_ expenses: [Expense], in interval: DateInterval) -> Decimal {
    expenses.reduce(Decimal(0)) { total, expense in
        guard interval.contains(expense.date), let group = expense.group, group.isFixedBudget,
              expense.date >= (group.fixedStart ?? group.createdAt), expense.countsAsSpending else { return total }
        return total + expense.myShare
    }
}

/// How full a budget bar is, for its colour. The card and every budget row use the same steps.
enum BudgetBarLevel: Equatable {
    case normal, nearing, close, over

    init(used: Double) {
        if used >= 1 {
            self = .over
        } else if used >= 0.85 {
            self = .close
        } else if used >= 0.7 {
            self = .nearing
        } else {
            self = .normal
        }
    }
}

func fixedBudgetStatus(for group: ExpenseGroup, expenses: [Expense]) -> FixedBudgetStatus? {
    guard let limit = group.fixedLimit else { return nil }
    let spent = fixedBudgetExpenses(for: group, in: expenses).reduce(Decimal(0)) { $0 + $1.myShare }
    return FixedBudgetStatus(group: group, limit: limit, start: group.fixedStart ?? group.createdAt, spent: spent)
}

/// The period a group's limit was last typed in, so "$1,200 a month" keeps reading that way. Device-only.
enum BudgetRhythm {
    private static func key(for group: ExpenseGroup) -> String {
        "budgetRhythm.\(group.remoteID?.uuidString ?? group.name)"
    }

    static func get(for group: ExpenseGroup, defaults: UserDefaults = .standard) -> BudgetPeriod? {
        defaults.string(forKey: key(for: group)).flatMap(BudgetPeriod.init(rawValue:))
    }

    static func set(_ period: BudgetPeriod?, for group: ExpenseGroup, defaults: UserDefaults = .standard) {
        defaults.set(period?.rawValue, forKey: key(for: group))
    }
}

struct GroupBudgetStatus: Identifiable {
    let group: ExpenseGroup
    /// nil when the group only tracks spending.
    let limit: Decimal?
    let spent: Decimal
    /// What `limit` and `spent` cover: the viewed period, or the budget's own longer rhythm
    /// (a monthly budget seen in the week view is measured month to date).
    let period: BudgetPeriod
    /// How much of `period` has passed, 0...1.
    let elapsed: Double
    /// True when measured over its own longer rhythm instead of the viewed period.
    let usesOwnRhythm: Bool
    var id: PersistentIdentifier { group.persistentModelID }

    var left: Decimal? { limit.map { $0 - spent } }
    var isOver: Bool { (left ?? 0) < 0 }
    var fractionUsed: Double {
        guard let limit, limit > 0 else { return 0 }
        return Double(truncating: (spent / limit) as NSDecimalNumber)
    }
}

struct BudgetOverview {
    let period: BudgetPeriod
    let offset: Int
    let interval: DateInterval
    /// Groups with a limit first (in `groups` order), then tracking-only groups.
    let groups: [GroupBudgetStatus]
    /// Spending in no group at all.
    let ungroupedSpent: Decimal
    /// Everything spent in the period, except limited (fixed) budgets.
    let totalSpent: Decimal
    /// The part of `totalSpent` that counts against `totalLimit`: Repeating budgets with a limit
    /// (or everything when only an overall budget is set). No limit and unbudgeted spending isn't in it.
    let limitedSpent: Decimal
    /// Sum of group limits; falls back to an overall budget when no group has one.
    let totalLimit: Decimal?
    /// How much of the period has passed, 0...1.
    let elapsed: Double

    var totalLeft: Decimal? { totalLimit.map { $0 - limitedSpent } }
    /// No limit budgets and spending in no budget.
    var noLimitSpent: Decimal { totalSpent - limitedSpent }
    var isPast: Bool { offset < 0 }
    var isCurrent: Bool { offset == 0 }
    var hasLimits: Bool { groups.contains { $0.limit != nil } }
}

/// The "All spending" line under the Expenses card: Repeating, Limited and No limit together.
struct BudgetCardTotals {
    struct Part: Equatable {
        let name: String
        let amount: Decimal
    }

    /// Only the kinds with spending, in a fixed order.
    let parts: [Part]
    let all: Decimal

    init(overview: BudgetOverview, fixedSpent: Decimal) {
        let candidates = [
            Part(name: "Repeating", amount: overview.limitedSpent),
            Part(name: "Limited", amount: fixedSpent),
            Part(name: "No limit", amount: overview.noLimitSpent),
        ]
        parts = candidates.filter { $0.amount > 0 }
        all = overview.totalSpent + fixedSpent
    }

    /// Hidden when one kind holds all the spending: the card's top number already says it.
    var showsAll: Bool { parts.count > 1 }
}

private func elapsedFraction(of interval: DateInterval, now: Date) -> Double {
    if now >= interval.end {
        return 1
    }
    if now <= interval.start {
        return 0
    }
    return now.timeIntervalSince(interval.start) / interval.duration
}

/// Each spending expense's figures, read once. SwiftData property reads are slow, so totalling
/// every budget over several periods reads them from here instead of the models.
/// Spending in fixed budgets is left out, as in the weekly/monthly/yearly view and Insights.
struct SpendingIndex {
    struct Entry {
        let expense: Expense
        let date: Date
        let share: Decimal
        let groupID: PersistentIdentifier?
    }

    let entries: [Entry]
    let byGroup: [PersistentIdentifier: [Entry]]

    init(_ expenses: [Expense]) {
        var entries: [Entry] = []
        entries.reserveCapacity(expenses.count)
        for expense in expenses {
            let group = expense.group
            if group?.isFixedBudget == true || !expense.countsAsSpending {
                continue
            }
            entries.append(Entry(expense: expense, date: expense.date, share: expense.myShare, groupID: group?.persistentModelID))
        }
        self.entries = entries
        var byGroup: [PersistentIdentifier: [Entry]] = [:]
        for entry in entries {
            if let groupID = entry.groupID {
                byGroup[groupID, default: []].append(entry)
            }
        }
        self.byGroup = byGroup
    }
}

private extension Array where Element == SpendingIndex.Entry {
    func total(in interval: DateInterval) -> Decimal {
        reduce(Decimal(0)) { interval.contains($1.date) ? $0 + $1.share : $0 }
    }
}

func budgetOverview(
    expenses: [Expense],
    budgets: [Budget],
    groups: [ExpenseGroup],
    period: BudgetPeriod,
    offset: Int,
    now: Date = Date(),
    rhythm: (ExpenseGroup) -> BudgetPeriod? = { BudgetRhythm.get(for: $0) }
) -> BudgetOverview {
    budgetOverview(spending: SpendingIndex(expenses), budgets: budgets, groups: groups, period: period, offset: offset, now: now, rhythm: rhythm)
}

/// Same as above from an index built once, for screens that need several periods.
func budgetOverview(
    spending index: SpendingIndex,
    budgets: [Budget],
    groups: [ExpenseGroup],
    period: BudgetPeriod,
    offset: Int,
    now: Date = Date(),
    rhythm: (ExpenseGroup) -> BudgetPeriod? = { BudgetRhythm.get(for: $0) }
) -> BudgetOverview {
    let groups = groups.filter { !$0.isFixedBudget }
    let interval = period.dateInterval(offset: offset, from: now)
    let spending = index.entries.filter { interval.contains($0.date) }

    let statuses = groups.map { group in
        // A budget set per month or year is judged over that whole month or year, not a slice of it.
        var measured = period
        if let own = rhythm(group), own.weeks > period.weeks, groupLimit(for: group, period: own, budgets: budgets) != nil {
            measured = own
        }
        // Anchor on today (or the viewed period's last moment) so a week starting in last month counts this month.
        let anchor = min(max(now, interval.start), interval.end.addingTimeInterval(-1))
        let measuredInterval = measured == period ? interval : measured.dateInterval(containing: anchor)
        let spent = (index.byGroup[group.persistentModelID] ?? []).total(in: measuredInterval)
        return GroupBudgetStatus(
            group: group,
            limit: groupLimit(for: group, period: measured, budgets: budgets),
            spent: spent,
            period: measured,
            elapsed: elapsedFraction(of: measuredInterval, now: now),
            usesOwnRhythm: measured != period
        )
    }
    let limited = statuses.filter { $0.limit != nil }
    let tracking = statuses.filter { $0.limit == nil }

    let groupTotal = groups.compactMap { groupLimit(for: $0, period: period, budgets: budgets) }.reduce(Decimal(0), +)
    let overall = budgets.first { $0.group == nil && $0.period == period }?.amount
    let totalLimit: Decimal? = limited.isEmpty ? overall : groupTotal

    let elapsed = elapsedFraction(of: interval, now: now)
    let totalSpent = spending.reduce(Decimal(0)) { $0 + $1.share }
    let limitedSpent: Decimal
    if !limited.isEmpty {
        let limitedIDs = Set(groups.filter { groupLimit(for: $0, period: period, budgets: budgets) != nil }.map(\.persistentModelID))
        limitedSpent = spending.filter { $0.groupID.map(limitedIDs.contains) ?? false }.reduce(Decimal(0)) { $0 + $1.share }
    } else if overall != nil {
        limitedSpent = totalSpent
    } else {
        limitedSpent = 0
    }

    return BudgetOverview(
        period: period,
        offset: offset,
        interval: interval,
        groups: limited + tracking,
        ungroupedSpent: spending.filter { $0.groupID == nil }.reduce(Decimal(0)) { $0 + $1.share },
        totalSpent: totalSpent,
        limitedSpent: limitedSpent,
        totalLimit: totalLimit,
        elapsed: elapsed
    )
}

// MARK: - Insights

struct BudgetForecast {
    /// Expected spending by the end of the period at the current pace (the final total for past periods).
    let projected: Decimal
    /// Positive: expected over budget by this much; negative: expected to have this much to spare.
    let overBy: Decimal
    /// What you can spend per day (or per month for a year) to finish on budget; nil for past periods.
    let allowance: Decimal?
    let allowanceUnit: String
}

func budgetForecast(_ overview: BudgetOverview, now: Date = Date()) -> BudgetForecast? {
    guard let limit = overview.totalLimit else { return nil }
    let unit = overview.period == .year ? "month" : "day"
    if overview.isPast || overview.elapsed >= 1 {
        return BudgetForecast(projected: overview.limitedSpent, overBy: overview.limitedSpent - limit, allowance: nil, allowanceUnit: unit)
    }
    // Early in a period the pace is noise; project the limit until a fifth of it has passed.
    let projected: Decimal
    if overview.elapsed < 0.2 {
        projected = max(overview.limitedSpent, limit)
    } else {
        projected = (overview.limitedSpent / Decimal(overview.elapsed)).roundedToCents
    }
    let remaining = remainingUnits(in: overview, now: now)
    let left = limit - overview.limitedSpent
    let allowance = remaining > 0 ? max(left, 0) / Decimal(remaining) : nil
    return BudgetForecast(projected: projected, overBy: projected - limit, allowance: allowance?.roundedToCents, allowanceUnit: unit)
}

/// Days left in a week or month (including today), months left in a year.
func remainingUnits(in overview: BudgetOverview, now: Date = Date()) -> Int {
    let calendar = Calendar.current
    guard now < overview.interval.end else { return 0 }
    let from = max(now, overview.interval.start)
    if overview.period == .year {
        let months = calendar.dateComponents([.month], from: calendar.startOfDay(for: from), to: overview.interval.end).month ?? 0
        return max(months, 1)
    }
    let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: from), to: overview.interval.end).day ?? 0
    return max(days, 1)
}

struct BudgetInsight: Identifiable {
    enum Kind {
        case attention, good
    }

    let kind: Kind
    let group: ExpenseGroup?
    let title: String
    let detail: String
    /// A limit worth switching to (per the overview's period), offered as a one-tap action.
    let suggestedLimit: Decimal?
    var id: String { "\(kind)-\(group?.name ?? "all")-\(title)" }
}

/// Plain rules a finance coach would apply: judge each budget against how much of the period has passed,
/// look at the last few periods for limits that are always too low, and point out money left over.
/// `history` holds the overviews for the periods before this one, oldest first.
func budgetInsights(_ overview: BudgetOverview, history: [BudgetOverview], expenses: [Expense] = [], now: Date = Date()) -> [BudgetInsight] {
    budgetInsights(overview, history: history, spending: SpendingIndex(expenses), now: now)
}

func budgetInsights(_ overview: BudgetOverview, history: [BudgetOverview], spending: SpendingIndex, now: Date = Date()) -> [BudgetInsight] {
    var insights: [BudgetInsight] = []
    let periodName = overview.period.rawValue.lowercased()
    let remaining = remainingUnits(in: overview, now: now)
    let unit = overview.period == .year ? "month" : "day"

    for status in overview.groups {
        guard let limit = status.limit, let left = status.left else { continue }
        let name = status.group.name
        let statusPeriod = status.period.rawValue.lowercased()
        // Recent history only means something when it's measured the same way as now.
        let pastSpending = status.usesOwnRhythm ? [] : history.compactMap { past in
            past.groups.first { $0.group.persistentModelID == status.group.persistentModelID }
        }
        let overCount = pastSpending.filter(\.isOver).count

        if status.isOver {
            var detail = "You've spent \(money(status.spent)) of \(money(limit))."
            var suggestion: Decimal?
            if pastSpending.count >= 3 && overCount >= pastSpending.count - 1 {
                let average = pastSpending.map(\.spent).reduce(Decimal(0), +) / Decimal(pastSpending.count)
                let rounded = roundUp(average, to: 5)
                if rounded > limit {
                    suggestion = rounded
                    detail = "It went over \(overCount) of the last \(pastSpending.count) \(periodName)s (average \(money(average.roundedToCents))). A limit of \(money(rounded)) would be more realistic, or plan to cut back."
                }
            }
            insights.append(BudgetInsight(kind: .attention, group: status.group, title: "\(name) is \(money(-left)) over.", detail: detail, suggestedLimit: suggestion))
        } else if overview.isCurrent && status.fractionUsed > status.elapsed + 0.15 && remaining > 0 && !status.usesOwnRhythm {
            let perUnit = (left / Decimal(remaining)).roundedToCents
            let used = Int((status.fractionUsed * 100).rounded())
            let gone = Int((status.elapsed * 100).rounded())
            insights.append(BudgetInsight(kind: .attention, group: status.group, title: "\(name) is ahead of pace.", detail: "\(used)% used with \(gone)% of the \(periodName) gone. Keep it under \(money(perUnit)) a \(unit) to finish on budget.", suggestedLimit: nil))
        } else if overview.isCurrent && status.usesOwnRhythm && status.fractionUsed > status.elapsed + 0.15 {
            let used = Int((status.fractionUsed * 100).rounded())
            let gone = Int((status.elapsed * 100).rounded())
            insights.append(BudgetInsight(kind: .attention, group: status.group, title: "\(name) is ahead of pace.", detail: "\(used)% of this \(statusPeriod)'s \(money(limit)) used with \(gone)% of the \(statusPeriod) gone.", suggestedLimit: nil))
        } else if status.spent > 0 {
            let scope = status.usesOwnRhythm ? " this \(statusPeriod)" : ""
            insights.append(BudgetInsight(kind: .good, group: status.group, title: "\(name) is on track.", detail: "\(money(left)) left of \(money(limit))\(scope).", suggestedLimit: nil))
        }
    }

    // Periods with no spending at all (often before the budget existed) say nothing about habits.
    let tracked = history.filter { $0.totalSpent > 0 }
    insights += spendingPatternInsights(overview, tracked: tracked, spending: spending, now: now)

    if let previous = history.last, previous.totalSpent > 0, let previousLeft = previous.totalLeft, previousLeft > 0 {
        insights.append(BudgetInsight(kind: .good, group: nil, title: "Last \(periodName) you were \(money(previousLeft)) under budget.", detail: "Consider moving it to savings so it doesn't get spent.", suggestedLimit: nil))
    }
    let underCount = tracked.filter { ($0.totalLeft ?? -1) >= 0 }.count
    if tracked.count >= 3 && underCount >= tracked.count - 1 {
        insights.append(BudgetInsight(kind: .good, group: nil, title: "Under budget \(underCount) of the last \(tracked.count) \(periodName)s.", detail: "Your limits fit how you actually spend. Keep it up.", suggestedLimit: nil))
    }
    return insights
}

/// Patterns beyond single budgets: pace against your usual, spending with no limit, one big purchase,
/// and weekend-heavy spending.
private func spendingPatternInsights(_ overview: BudgetOverview, tracked: [BudgetOverview], spending: SpendingIndex, now: Date) -> [BudgetInsight] {
    var insights: [BudgetInsight] = []
    let periodName = overview.period.rawValue.lowercased()
    let scope = overview.isCurrent ? "this \(periodName)" : periodName

    // Pace against the usual: compare where this period is heading with the recent average.
    if overview.isCurrent, tracked.count >= 2, overview.elapsed >= 0.2, overview.totalSpent > 0 {
        let usual = tracked.map(\.totalSpent).reduce(Decimal(0), +) / Decimal(tracked.count)
        let projected = overview.totalSpent / Decimal(overview.elapsed)
        if usual > 0 {
            let ratio = Double(truncating: (projected / usual) as NSDecimalNumber)
            let percent = Int((abs(ratio - 1) * 100).rounded())
            if ratio >= 1.2 {
                insights.append(BudgetInsight(kind: .attention, group: nil, title: "Spending is running \(percent)% above your usual \(periodName).", detail: "You usually spend about \(money(usual.roundedToCents)). At this pace you'll reach \(money(projected.roundedToCents)).", suggestedLimit: nil))
            } else if ratio <= 0.85 {
                insights.append(BudgetInsight(kind: .good, group: nil, title: "Spending is \(percent)% below your usual \(periodName).", detail: "You usually spend about \(money(usual.roundedToCents)). Nice restraint.", suggestedLimit: nil))
            }
        }
    }

    // Money spent with no limit at all.
    let uncapped = overview.ungroupedSpent + overview.groups.filter { $0.limit == nil }.map(\.spent).reduce(Decimal(0), +)
    if overview.hasLimits, overview.totalSpent > 0, uncapped > 0, uncapped / overview.totalSpent >= Decimal(string: "0.15")! {
        let share = Int((Double(truncating: (uncapped / overview.totalSpent) as NSDecimalNumber) * 100).rounded())
        insights.append(BudgetInsight(kind: .attention, group: nil, title: "\(money(uncapped)) \(scope) has no limit.", detail: "That's \(share)% of your spending. Giving those budgets a limit keeps the total in check.", suggestedLimit: nil))
    }

    let inPeriod = spending.entries.filter { overview.interval.contains($0.date) }

    // One purchase taking a big share.
    if overview.totalSpent > 0, let biggest = inPeriod.max(by: { $0.share < $1.share }), inPeriod.count >= 3 {
        let share = Double(truncating: (biggest.share / overview.totalSpent) as NSDecimalNumber)
        if share >= 0.3 {
            insights.append(BudgetInsight(kind: .attention, group: biggest.expense.group, title: "\(biggest.expense.title) was \(Int((share * 100).rounded()))% of your spending \(scope).", detail: "One \(money(biggest.share)) purchase. Worth checking it was planned.", suggestedLimit: nil))
        }
    }

    // Weekend-heavy spending over the last eight weeks.
    let calendar = Calendar.current
    if let since = calendar.date(byAdding: .weekOfYear, value: -8, to: now) {
        let recent = spending.entries.filter { $0.date >= since && $0.date <= now }
        let total = recent.map(\.share).reduce(Decimal(0), +)
        let weekend = recent.filter { calendar.isDateInWeekend($0.date) }.map(\.share).reduce(Decimal(0), +)
        if recent.count >= 8, total > 0 {
            let share = Double(truncating: (weekend / total) as NSDecimalNumber)
            if share >= 0.55 {
                insights.append(BudgetInsight(kind: .attention, group: nil, title: "\(Int((share * 100).rounded()))% of your spending happens at weekends.", detail: "Over the last 8 weeks. Setting a weekend amount in advance can help.", suggestedLimit: nil))
            }
        }
    }
    return insights
}

private func money(_ amount: Decimal) -> String {
    amount.formatted(.currency(code: AppCurrency.code))
}

private func roundUp(_ amount: Decimal, to step: Decimal) -> Decimal {
    var value = amount / step
    var result = Decimal()
    NSDecimalRound(&result, &value, 0, .up)
    return result * step
}

// MARK: - Labels

/// One slice of a budget's spending: a label, or "No label" when `label` is nil.
struct LabelShare: Identifiable {
    let label: BudgetLabel?
    let spent: Decimal
    let count: Int

    var id: String { label.map { "\($0.persistentModelID.hashValue)" } ?? "none" }
}

/// How a budget's spending splits across its labels, in the user's label order, then "No label"
/// (only when something has none). Counts what the budget counts: your share of expenses in it,
/// inside `interval` (nil: all of them, as a fixed budget does). Every label is listed, even at $0.
func labelBreakdown(_ expenses: [Expense], group: ExpenseGroup, in interval: DateInterval?) -> [LabelShare] {
    let inBudget = expenses.filter { expense in
        expense.group?.persistentModelID == group.persistentModelID
            && expense.countsAsSpending
            && (interval?.contains(expense.date) ?? true)
    }
    var shares = group.sortedLabels.map { label in
        let tagged = inBudget.filter { $0.label?.persistentModelID == label.persistentModelID }
        return LabelShare(label: label, spent: tagged.reduce(Decimal(0)) { $0 + $1.myShare }, count: tagged.count)
    }
    let unlabelled = inBudget.filter { $0.label == nil }
    if !unlabelled.isEmpty {
        shares.append(LabelShare(label: nil, spent: unlabelled.reduce(Decimal(0)) { $0 + $1.myShare }, count: unlabelled.count))
    }
    return shares
}

/// A label's part of the whole, 0...1 (0 when nothing was spent).
func labelFraction(_ share: LabelShare, of shares: [LabelShare]) -> Double {
    let total = shares.reduce(Decimal(0)) { $0 + $1.spent }
    guard total > 0 else { return 0 }
    return Double(truncating: (share.spent / total) as NSDecimalNumber)
}
