import Testing
import Foundation
import SwiftData
@testable import DebtsBook

struct BudgetModelTests {

    @Test func personalExpenseUnderBudgetHasNoWarning() {
        let budget = Budget(amount: 100, period: .week)
        let warnings = exceededBudgetWarnings(budgets: [budget], expenses: [], amount: 50, date: Date())
        #expect(warnings.isEmpty)
    }

    @Test func personalExpenseOverGlobalBudgetWarns() {
        let budget = Budget(amount: 100, period: .week)
        let existing = Expense(title: "Groceries", amount: 80, date: Date())
        let warnings = exceededBudgetWarnings(budgets: [budget], expenses: [existing], amount: 30, date: Date())
        #expect(warnings.count == 1)
        #expect(warnings.first?.contains("exceeds your weekly budget") == true)
    }

    @Test func exactlyAtBudgetDoesNotWarn() {
        let budget = Budget(amount: 100, period: .week)
        let warnings = exceededBudgetWarnings(budgets: [budget], expenses: [], amount: 100, date: Date())
        #expect(warnings.isEmpty)
    }

    @Test func sharedExpensesDoNotCountTowardPersonalBudget() {
        let budget = Budget(amount: 50, period: .week)
        let friend = Friend(name: "Ana")
        let shared = Expense(title: "Dinner", amount: 200, friend: friend, paidByMe: true, date: Date())
        let warnings = exceededBudgetWarnings(budgets: [budget], expenses: [shared], amount: 10, date: Date())
        #expect(warnings.isEmpty)
    }

    @Test func editingAnExpenseExcludesItFromItsOwnTotal() {
        let budget = Budget(amount: 100, period: .week)
        let existing = Expense(title: "Groceries", amount: 90, date: Date())
        let warnings = exceededBudgetWarnings(
            budgets: [budget],
            expenses: [existing],
            amount: 90,
            date: Date(),
            excluding: existing.persistentModelID
        )
        #expect(warnings.isEmpty)
    }

    @Test func groupedSharedExpenseCountsMyShareTowardBudgets() {
        let food = ExpenseGroup(name: "Food")
        let budget = Budget(amount: 50, period: .week, group: food)
        let shared = Expense(title: "Dinner", amount: 80, friend: Friend(name: "Ana"), group: food, paidByMe: true, date: Date())
        let warnings = exceededBudgetWarnings(budgets: [budget], expenses: [shared], amount: 15, date: Date(), groupID: food.persistentModelID)
        #expect(warnings.count == 1)
        #expect(warnings.first?.contains("takes Food") == true)
    }

    @Test func groupBudgetOnlyCountsMatchingGroup() {
        let food = ExpenseGroup(name: "Food")
        let transport = ExpenseGroup(name: "Transport")
        let budget = Budget(amount: 50, period: .week, group: food)
        let transportExpense = Expense(title: "Bus", amount: 200, group: transport, date: Date())
        let warnings = exceededBudgetWarnings(budgets: [budget], expenses: [transportExpense], amount: 10, date: Date(), groupID: food.persistentModelID)
        #expect(warnings.isEmpty)
    }

    @Test func groupBudgetWarnsWhenItsOwnGroupIsOver() {
        let food = ExpenseGroup(name: "Food")
        let budget = Budget(amount: 50, period: .week, group: food)
        let existing = Expense(title: "Groceries", amount: 40, group: food, date: Date())
        let warnings = exceededBudgetWarnings(budgets: [budget], expenses: [existing], amount: 20, date: Date(), groupID: food.persistentModelID)
        #expect(warnings.count == 1)
        #expect(warnings.first?.contains("takes Food") == true)
    }

    @Test func budgetStoredForEveryPeriodWarnsOnceInItsRhythm() {
        let food = ExpenseGroup(name: "Food")
        let budgets = BudgetPeriod.allCases.map { Budget(amount: $0.convert(100, from: .week), period: $0, group: food) }
        let existing = Expense(title: "Groceries", amount: 95, group: food, date: Date())
        let warnings = exceededBudgetWarnings(budgets: budgets, expenses: [existing], amount: 20, date: Date(), groupID: food.persistentModelID, rhythm: { _ in .week })
        #expect(warnings.count == 1)
        #expect(warnings.first?.contains("weekly") == true)
    }

    @Test func overallBudgetIsIgnoredOnceBudgetsHaveLimits() {
        let food = ExpenseGroup(name: "Food")
        let budgets = [Budget(amount: 10, period: .week), Budget(amount: 500, period: .week, group: food)]
        let warnings = exceededBudgetWarnings(budgets: budgets, expenses: [], amount: 50, date: Date(), groupID: nil)
        #expect(warnings.isEmpty)
    }

    @Test func previousPeriodIntervalIsImmediatelyBeforeCurrent() {
        let current = BudgetPeriod.month.dateInterval()
        let previous = BudgetPeriod.month.dateInterval(offset: -1)
        #expect(previous.end == current.start)
    }

    @Test func spendingHistoryTotalsEachPeriodOldestFirst() {
        let now = Date()
        let lastWeek = BudgetPeriod.week.dateInterval(offset: -1, from: now).start.addingTimeInterval(3600)
        let thisWeek = Expense(title: "Coffee", amount: 5, date: now)
        let earlier = Expense(title: "Books", amount: 40, date: lastWeek)
        let shared = Expense(title: "Dinner", amount: 100, friend: Friend(name: "Ana"), paidByMe: true, date: now)

        let history = personalSpendingHistory(expenses: [thisWeek, earlier, shared], period: .week, count: 3, now: now)

        #expect(history.map(\.offset) == [-2, -1, 0])
        #expect(history.map(\.total) == [0, 40, 5])
    }

    @Test func spendingHistoryCanEndAtAnEarlierPeriod() {
        let history = personalSpendingHistory(expenses: [], period: .month, count: 6, endOffset: -10)
        #expect(history.first?.offset == -15)
        #expect(history.last?.offset == -10)
    }

    @Test func spendingHistorySplitsTotalsByGroup() {
        let now = Date()
        let food = ExpenseGroup(name: "Food")
        let lunch = Expense(title: "Lunch", amount: 20, group: food, date: now)
        let snack = Expense(title: "Snack", amount: 5, group: food, date: now)
        let misc = Expense(title: "Misc", amount: 10, date: now)

        let history = personalSpendingHistory(expenses: [lunch, snack, misc], period: .week, count: 1, now: now)

        #expect(history.first?.byGroup == ["Food": 25, PeriodSpending.noGroupName: 10])
        #expect(history.first?.total == 35)
    }

    @Test func spendingHistoryCountsMyShareOfGroupedSharedExpenses() {
        let now = Date()
        let food = ExpenseGroup(name: "Food")
        let friend = Friend(name: "Ana")
        let grouped = Expense(title: "Dinner", amount: 80, friend: friend, group: food, date: now)
        let ungrouped = Expense(title: "Taxi", amount: 30, friend: friend, date: now)
        let history = personalSpendingHistory(expenses: [grouped, ungrouped], period: .week, count: 1, now: now)
        #expect(history.first?.total == 40)
        #expect(history.first?.byGroup["Food"] == 40)
    }

    @Test func offsetOfDateRoundTripsWithDateInterval() {
        let now = Date()
        for period in BudgetPeriod.allCases {
            for offset in [0, -1, -7, -30] {
                let date = period.dateInterval(offset: offset, from: now).start.addingTimeInterval(3600)
                #expect(period.offset(of: date, from: now) == offset)
            }
        }
    }
}

@MainActor
struct BudgetPlanTests {

    private var context: ModelContext { TestModelContainer.shared.mainContext }

    /// Wednesday noon of a fixed week, so pace math doesn't depend on today's date.
    private let now: Date = {
        var components = DateComponents()
        components.year = 2026
        components.month = 12
        components.day = 2
        components.hour = 12
        return Calendar.current.date(from: components)!
    }()

    private func group(_ name: String) -> ExpenseGroup {
        let group = ExpenseGroup(name: name)
        context.insert(group)
        return group
    }

    @Test func convertsBetweenPeriods() {
        #expect(BudgetPeriod.month.convert(250, from: .week) == Decimal(string: "1083.33"))
        #expect(BudgetPeriod.year.convert(250, from: .week) == 13000)
        #expect(BudgetPeriod.week.convert(1200, from: .month) == Decimal(string: "276.92"))
        #expect(BudgetPeriod.week.convert(40, from: .week) == 40)
    }

    @Test func groupLimitPrefersItsOwnPeriodThenConverts() {
        let food = group("Food")
        let monthly = Budget(amount: 1200, period: .month, group: food)
        #expect(groupLimit(for: food, period: .month, budgets: [monthly]) == 1200)
        #expect(groupLimit(for: food, period: .week, budgets: [monthly]) == Decimal(string: "276.92"))
        #expect(groupLimit(for: group("Gifts"), period: .week, budgets: [monthly]) == nil)
    }

    @Test func settingALimitWritesAllThreePeriods() throws {
        let food = group("Food Setter")
        setGroupLimit(1200, per: .month, for: food, budgets: [], in: context)
        let rows = try context.fetch(FetchDescriptor<Budget>()).filter { $0.group?.persistentModelID == food.persistentModelID }
        #expect(rows.count == 3)
        #expect(rows.first { $0.period == .month }?.amount == 1200)
        #expect(rows.first { $0.period == .year }?.amount == 14400)
        #expect(BudgetRhythm.get(for: food) == .month)

        setGroupLimit(nil, per: .month, for: food, budgets: rows, in: context)
        let after = try context.fetch(FetchDescriptor<Budget>()).filter { $0.group?.persistentModelID == food.persistentModelID }
        #expect(after.isEmpty)
        #expect(BudgetRhythm.get(for: food) == nil)
    }

    @Test func fixedBudgetCountsSpendingFromItsStartDate() {
        let trip = group("Trip Fixed")
        trip.fixedLimit = 800
        trip.fixedStart = Calendar.current.date(byAdding: .day, value: -20, to: now)!
        let before = Expense(title: "Old", amount: 500, group: trip, date: Calendar.current.date(byAdding: .day, value: -30, to: now)!)
        let flights = Expense(title: "Flights", amount: 600, group: trip, date: Calendar.current.date(byAdding: .day, value: -15, to: now)!)
        let hotel = Expense(title: "Hotel", amount: 120, group: trip, date: now)
        let other = Expense(title: "Lunch", amount: 20, date: now)

        let status = fixedBudgetStatus(for: trip, expenses: [before, flights, hotel, other])

        #expect(status?.spent == 720)
        #expect(status?.left == 80)
        #expect(status?.isOver == false)
        #expect(fixedBudgetStatus(for: group("Not Fixed"), expenses: [hotel]) == nil)
    }

    @Test func fixedBudgetsStayOutOfThePeriodOverview() {
        let trip = group("Trip Overview")
        trip.fixedLimit = 800
        trip.fixedStart = now
        let food = group("Food Overview")
        let budgets = [Budget(amount: 300, period: .week, group: food)]
        let expenses = [
            Expense(title: "Hotel", amount: 200, group: trip, date: now),
            Expense(title: "Lunch", amount: 20, group: food, date: now),
        ]

        let overview = budgetOverview(expenses: expenses, budgets: budgets, groups: [trip, food], period: .week, offset: 0, now: now)

        #expect(overview.groups.map(\.group.name) == ["Food Overview"])
        #expect(overview.totalSpent == 20)
        #expect(overview.totalLimit == 300)
        #expect(personalSpendingHistory(expenses: expenses, period: .week, count: 1, now: now).first?.total == 20)
    }

    @Test func switchingBetweenFixedAndARepeatingLimit() throws {
        let trip = group("Trip Switch")
        setGroupLimit(100, per: .week, for: trip, budgets: [], in: context)
        let rows = try context.fetch(FetchDescriptor<Budget>()).filter { $0.group?.persistentModelID == trip.persistentModelID }
        #expect(rows.count == 3)

        setFixedLimit(800, from: now, for: trip, budgets: rows, in: context)
        let afterFixed = try context.fetch(FetchDescriptor<Budget>()).filter { $0.group?.persistentModelID == trip.persistentModelID }
        #expect(afterFixed.isEmpty)
        #expect(trip.fixedLimit == 800)
        #expect(trip.fixedStart == Calendar.current.startOfDay(for: now))
        #expect(BudgetRhythm.get(for: trip) == nil)

        setGroupLimit(50, per: .week, for: trip, budgets: afterFixed, in: context)
        #expect(!trip.isFixedBudget)
        #expect(trip.fixedStart == nil)
    }

    @Test func limitKindReadsBackWhatWasSaved() throws {
        let food = group("Food Kind")
        applyLimit(.month, amount: 1200, start: now, to: food, budgets: [], in: context)
        var rows = try context.fetch(FetchDescriptor<Budget>()).filter { $0.group?.persistentModelID == food.persistentModelID }
        #expect(BudgetLimitKind.of(food, budgets: rows) == .month)
        #expect(groupLimit(for: food, period: .month, budgets: rows) == 1200)

        applyLimit(.total, amount: 800, start: now, to: food, budgets: rows, in: context)
        rows = try context.fetch(FetchDescriptor<Budget>()).filter { $0.group?.persistentModelID == food.persistentModelID }
        #expect(BudgetLimitKind.of(food, budgets: rows) == .total)
        #expect(rows.isEmpty)

        applyLimit(.none, amount: nil, start: now, to: food, budgets: rows, in: context)
        #expect(BudgetLimitKind.of(food, budgets: []) == .none)
        #expect(!food.isFixedBudget)
    }

    @Test func conversionLineOnlyForRepeatingLimits() {
        #expect(budgetConversionLine(100, kind: .week)?.hasPrefix("≈ ") == true)
        #expect(budgetConversionLine(100, kind: .total) == nil)
        #expect(budgetConversionLine(nil, kind: .month) == nil)
        #expect(BudgetLimitKind.month.amountLabel == "Per month")
        #expect(BudgetLimitKind.total.amountLabel == "Total")
    }

    @Test func fixedBudgetWarnsWhenAnExpenseTakesItOver() {
        let trip = group("Trip Warning")
        trip.fixedLimit = 800
        trip.fixedStart = Calendar.current.date(byAdding: .day, value: -10, to: now)!
        let spent = Expense(title: "Flights", amount: 700, group: trip, date: now)

        let over = exceededBudgetWarnings(budgets: [], expenses: [spent], amount: 150, date: now, groupID: trip.persistentModelID, groups: [trip])
        let under = exceededBudgetWarnings(budgets: [], expenses: [spent], amount: 50, date: now, groupID: trip.persistentModelID, groups: [trip])

        #expect(over.count == 1)
        #expect(over.first?.contains("Trip Warning") == true)
        #expect(under.isEmpty)
    }

    @Test func totalIsTheSumOfGroupLimits() {
        let food = group("Food Total")
        let transport = group("Transport Total")
        let gifts = group("Gifts Total")
        let budgets = [
            Budget(amount: 300, period: .week, group: food),
            Budget(amount: 40, period: .week, group: transport),
            Budget(amount: 999, period: .week),
        ]
        let expenses = [
            Expense(title: "Lunch", amount: 20, group: food, date: now),
            Expense(title: "Present", amount: 30, group: gifts, date: now),
            Expense(title: "Coffee", amount: 5, date: now),
        ]
        let overview = budgetOverview(expenses: expenses, budgets: budgets, groups: [food, transport, gifts], period: .week, offset: 0, now: now)
        #expect(overview.totalLimit == 340)
        #expect(overview.totalSpent == 55)
        #expect(overview.ungroupedSpent == 5)
        // Limited groups first, then tracking-only groups with spending.
        #expect(overview.groups.map(\.group.name) == ["Food Total", "Transport Total", "Gifts Total"])
        #expect(overview.groups.last?.limit == nil)
    }

    @Test func labelsSplitABudgetsSpending() {
        let fun = group("Free Labels")
        let clothes = BudgetLabel(name: "Clothes", colorName: "pink", group: fun, sortOrder: 0)
        let skin = BudgetLabel(name: "Skin care", colorName: "green", group: fun, sortOrder: 1)
        let games = BudgetLabel(name: "Games", colorName: "purple", group: fun, sortOrder: 2)
        let other = group("Other Labels")
        let expenses = [
            Expense(title: "Jeans", amount: 80, group: fun, date: now),
            Expense(title: "Socks", amount: 20, group: fun, date: now),
            Expense(title: "Cream", amount: 30, group: fun, date: now),
            Expense(title: "Snack", amount: 10, group: fun, date: now),
            Expense(title: "Last year", amount: 500, group: fun, date: Calendar.current.date(byAdding: .year, value: -1, to: now)!),
            Expense(title: "Elsewhere", amount: 99, group: other, date: now),
        ]
        for (expense, label) in zip(expenses, [clothes, clothes, skin]) { expense.label = label }
        [clothes, skin, games].forEach { context.insert($0) }
        expenses.forEach { context.insert($0) }

        let shares = labelBreakdown(expenses, group: fun, in: BudgetPeriod.month.dateInterval(offset: 0, from: now))
        #expect(shares.map { $0.label?.name ?? "No label" } == ["Clothes", "Skin care", "Games", "No label"])
        #expect(shares.map(\.spent) == [100, 30, 0, 10])
        #expect(shares.map(\.count) == [2, 1, 0, 1])
        #expect(abs(labelFraction(shares[0], of: shares) - 100.0 / 140.0) < 0.0001)

        let allTime = labelBreakdown(expenses, group: fun, in: nil)
        #expect(allTime.last?.spent == 510)
    }

    @Test func noLabelIsLeftOutWhenEverythingHasOne() {
        let fun = group("Free AllLabelled")
        let clothes = BudgetLabel(name: "Clothes", colorName: "pink", group: fun)
        let expense = Expense(title: "Jeans", amount: 80, group: fun, date: now)
        expense.label = clothes
        context.insert(clothes)
        context.insert(expense)
        let shares = labelBreakdown([expense], group: fun, in: nil)
        #expect(shares.map { $0.label?.name } == ["Clothes"])
    }

    @Test func onlyRepeatingLimitsCountAgainstTheTotal() {
        let food = group("Food Against")
        let gifts = group("Gifts Against")
        let budgets = [Budget(amount: 300, period: .week, group: food)]
        let expenses = [
            Expense(title: "Lunch", amount: 20, group: food, date: now),
            Expense(title: "Present", amount: 30, group: gifts, date: now),
            Expense(title: "Coffee", amount: 5, date: now),
        ]
        let overview = budgetOverview(expenses: expenses, budgets: budgets, groups: [food, gifts], period: .week, offset: 0, now: now)
        #expect(overview.totalSpent == 55)
        #expect(overview.limitedSpent == 20)
        #expect(overview.noLimitSpent == 35)
        #expect(overview.totalLeft == 280)
    }

    @Test func anOverallBudgetCountsEverything() {
        let gifts = group("Gifts Overall")
        let budgets = [Budget(amount: 100, period: .week)]
        let expenses = [
            Expense(title: "Present", amount: 30, group: gifts, date: now),
            Expense(title: "Coffee", amount: 5, date: now),
        ]
        let overview = budgetOverview(expenses: expenses, budgets: budgets, groups: [gifts], period: .week, offset: 0, now: now)
        #expect(overview.limitedSpent == 35)
        #expect(overview.totalLeft == 65)
    }

    @Test func cardShowsAllSpendingAcrossBudgetKinds() {
        let food = group("Food Card")
        let budgets = [Budget(amount: 300, period: .week, group: food)]
        let expenses = [
            Expense(title: "Lunch", amount: 20, group: food, date: now),
            Expense(title: "Coffee", amount: 5, date: now),
        ]
        let overview = budgetOverview(expenses: expenses, budgets: budgets, groups: [food], period: .week, offset: 0, now: now)

        let totals = BudgetCardTotals(overview: overview, fixedSpent: 200)
        #expect(totals.all == 225)
        #expect(totals.parts == [.init(name: "Repeating", amount: 20), .init(name: "Limited", amount: 200), .init(name: "No limit", amount: 5)])
        #expect(totals.showsAll)

        let repeatingOnly = budgetOverview(expenses: [expenses[0]], budgets: budgets, groups: [food], period: .week, offset: 0, now: now)
        #expect(!BudgetCardTotals(overview: repeatingOnly, fixedSpent: 0).showsAll)
    }

    @Test func monthlyBudgetInWeekViewIsMeasuredMonthToDate() {
        let subs = group("Subscriptions Rhythm")
        let budgets = BudgetPeriod.allCases.map { Budget(amount: $0.convert(60, from: .month), period: $0, group: subs) }
        let earlierThisMonth = Calendar.current.date(byAdding: .day, value: -1, to: now)!
        let overview = budgetOverview(
            expenses: [Expense(title: "Netflix", amount: 22.99, group: subs, date: earlierThisMonth)],
            budgets: budgets, groups: [subs], period: .week, offset: 0, now: now,
            rhythm: { _ in .month }
        )
        let status = overview.groups.first
        #expect(status?.usesOwnRhythm == true)
        #expect(status?.period == .month)
        #expect(status?.limit == 60)
        #expect(status?.spent == Decimal(string: "22.99"))
        #expect(status?.isOver == false)
        // The weekly total still uses the converted share.
        #expect(overview.totalLimit == Decimal(string: "13.85"))
    }

    @Test func groupsWithoutLimitOrSpendingStillShow() {
        let empty = group("Empty Budget")
        let overview = budgetOverview(expenses: [], budgets: [], groups: [empty], period: .week, offset: 0, now: now)
        #expect(overview.groups.map(\.group.name) == ["Empty Budget"])
    }

    @Test func overallBudgetIsTheFallbackWithoutGroupLimits() {
        let overview = budgetOverview(expenses: [], budgets: [Budget(amount: 500, period: .week)], groups: [], period: .week, offset: 0, now: now)
        #expect(overview.totalLimit == 500)
        #expect(!overview.hasLimits)
    }

    @Test func pastPeriodForecastIsTheFinalResult() {
        let food = group("Food Past")
        let lastWeek = Calendar.current.date(byAdding: .day, value: -7, to: now)!
        let overview = budgetOverview(
            expenses: [Expense(title: "Feast", amount: 120, group: food, date: lastWeek)],
            budgets: [Budget(amount: 100, period: .week, group: food)],
            groups: [food], period: .week, offset: -1, now: now
        )
        let forecast = budgetForecast(overview, now: now)
        #expect(overview.isPast)
        #expect(forecast?.overBy == 20)
        #expect(forecast?.allowance == nil)
    }

    @Test func overBudgetGroupNeedsAttention() {
        let transport = group("Transport Over")
        let overview = budgetOverview(
            expenses: [Expense(title: "Taxi", amount: 48, group: transport, date: now)],
            budgets: [Budget(amount: 40, period: .week, group: transport)],
            groups: [transport], period: .week, offset: 0, now: now
        )
        let insights = budgetInsights(overview, history: [], now: now)
        #expect(insights.first?.kind == .attention)
        #expect(insights.first?.title.contains("over") == true)
    }

    @Test func groupOverInMostRecentPeriodsGetsARealisticLimit() {
        let transport = group("Transport Habit")
        let budgets = [Budget(amount: 40, period: .week, group: transport)]
        let expenses = (0...4).map { weeksAgo in
            Expense(title: "Bus", amount: 47, group: transport, date: Calendar.current.date(byAdding: .day, value: -7 * weeksAgo, to: now)!)
        }
        let history = (-4 ... -1).map { budgetOverview(expenses: expenses, budgets: budgets, groups: [transport], period: .week, offset: $0, now: now) }
        let current = budgetOverview(expenses: expenses, budgets: budgets, groups: [transport], period: .week, offset: 0, now: now)
        let insight = budgetInsights(current, history: history, now: now).first { $0.group?.name == "Transport Habit" }
        #expect(insight?.suggestedLimit == 50)
    }

    @Test func spendingAheadOfPaceIsFlagged() {
        let food = group("Food Pace")
        // Wednesday noon is ~36% of the week; 90% used is well ahead.
        let overview = budgetOverview(
            expenses: [Expense(title: "Groceries", amount: 90, group: food, date: now)],
            budgets: [Budget(amount: 100, period: .week, group: food)],
            groups: [food], period: .week, offset: 0, now: now
        )
        let insight = budgetInsights(overview, history: [], now: now).first
        #expect(insight?.title.contains("ahead of pace") == true)
    }

    @Test func leftoverLastPeriodSuggestsSavings() {
        let food = group("Food Savings")
        let budgets = [Budget(amount: 100, period: .week, group: food)]
        let lastWeek = Calendar.current.date(byAdding: .day, value: -7, to: now)!
        let expenses = [Expense(title: "Lunch", amount: 60, group: food, date: lastWeek)]
        let history = [budgetOverview(expenses: expenses, budgets: budgets, groups: [food], period: .week, offset: -1, now: now)]
        let current = budgetOverview(expenses: expenses, budgets: budgets, groups: [food], period: .week, offset: 0, now: now)
        let insights = budgetInsights(current, history: history, now: now)
        #expect(insights.contains { $0.title.contains("under budget") && $0.kind == .good })
    }

    @Test func spendingWellAboveUsualIsFlagged() {
        let food = group("Food Usual")
        let budgets = [Budget(amount: 1000, period: .week, group: food)]
        var expenses = (1...3).map { weeksAgo in
            Expense(title: "Shop", amount: 100, group: food, date: Calendar.current.date(byAdding: .day, value: -7 * weeksAgo, to: now)!)
        }
        expenses.append(Expense(title: "Big shop", amount: 200, group: food, date: now))
        let history = (-3 ... -1).map { budgetOverview(expenses: expenses, budgets: budgets, groups: [food], period: .week, offset: $0, now: now) }
        let current = budgetOverview(expenses: expenses, budgets: budgets, groups: [food], period: .week, offset: 0, now: now)
        let insights = budgetInsights(current, history: history, expenses: expenses, now: now)
        #expect(insights.contains { $0.title.contains("above your usual week") })
    }

    @Test func uncappedSpendingIsFlagged() {
        let food = group("Food Capped")
        let gifts = group("Gifts Uncapped")
        let overview = budgetOverview(
            expenses: [Expense(title: "Lunch", amount: 20, group: food, date: now), Expense(title: "Present", amount: 30, group: gifts, date: now)],
            budgets: [Budget(amount: 100, period: .week, group: food)],
            groups: [food, gifts], period: .week, offset: 0, now: now
        )
        let insights = budgetInsights(overview, history: [], now: now)
        #expect(insights.contains { $0.title.contains("has no limit") })
    }

    @Test func emptyPastPeriodsDontCountAsUnderBudget() {
        let food = group("Food Empty")
        let budgets = [Budget(amount: 100, period: .week, group: food)]
        let history = (-4 ... -1).map { budgetOverview(expenses: [], budgets: budgets, groups: [food], period: .week, offset: $0, now: now) }
        let current = budgetOverview(expenses: [], budgets: budgets, groups: [food], period: .week, offset: 0, now: now)
        #expect(budgetInsights(current, history: history, now: now).isEmpty)
    }

    /// The one-pass totals must match adding up every expense directly, for every budget and period.
    @Test func overviewMatchesAddingUpEachExpense() {
        let food = group("Food Index")
        let transport = group("Transport Index")
        let trip = group("Trip Index")
        trip.fixedLimit = 500
        let ana = Friend(name: "Ana Index")
        context.insert(ana)
        let groups = [food, transport, trip]
        let budgets = [Budget(amount: 120, period: .week, group: food), Budget(amount: 500, period: .month, group: food)]
        var expenses: [Expense] = []
        for day in 0..<70 {
            let date = Calendar.current.date(byAdding: .hour, value: -day * 20, to: now)!
            expenses.append(Expense(title: "Lunch", amount: Decimal(10 + day % 7), group: groups[day % 3], date: date))
            if day % 4 == 0 {
                expenses.append(Expense(title: "Coffee", amount: 4, date: date))
            }
            if day % 5 == 0 {
                let shared = Expense(title: "Dinner", amount: 60, friend: ana, paidByMe: day % 2 == 0, splitType: .equally, date: date)
                shared.group = day % 10 == 0 ? food : nil
                expenses.append(shared)
            }
        }

        for period in [BudgetPeriod.week, .month] {
            for offset in -3...0 {
                let overview = budgetOverview(expenses: expenses, budgets: budgets, groups: groups, period: period, offset: offset, now: now, rhythm: { _ in nil })
                let interval = period.dateInterval(offset: offset, from: now)
                let counted = expenses.filter { $0.countsAsSpending && !($0.group?.isFixedBudget ?? false) && interval.contains($0.date) }
                #expect(overview.totalSpent == counted.reduce(Decimal(0)) { $0 + $1.myShare })
                #expect(overview.ungroupedSpent == counted.filter { $0.group == nil }.reduce(Decimal(0)) { $0 + $1.myShare })
                #expect(overview.groups.map(\.group.name).sorted() == ["Food Index", "Transport Index"])
                for status in overview.groups {
                    let spent = counted.filter { $0.group === status.group }.reduce(Decimal(0)) { $0 + $1.myShare }
                    #expect(status.spent == spent, "\(status.group.name) \(period) \(offset)")
                }
            }
        }
    }

    @Test func fixedSpendingCountsOnlyFixedBudgetsInThePeriod() {
        let trip = group("Trip Card")
        trip.fixedLimit = 1000
        trip.fixedStart = Calendar.current.date(byAdding: .day, value: -30, to: now)
        let food = group("Food Card")
        let ana = Friend(name: "Ana Card")
        context.insert(ana)
        let week = BudgetPeriod.week.dateInterval(offset: 0, from: now)
        let lastMonth = Calendar.current.date(byAdding: .day, value: -20, to: now)!
        let sharedTrip = Expense(title: "Hotel", amount: 100, friend: ana, paidByMe: true, splitType: .equally, date: now)
        sharedTrip.group = trip
        let expenses = [
            Expense(title: "Flight", amount: 300, group: trip, date: now),
            sharedTrip,
            Expense(title: "Earlier flight", amount: 200, group: trip, date: lastMonth),
            Expense(title: "Lunch", amount: 20, group: food, date: now),
            Expense(title: "Coffee", amount: 5, date: now),
        ]
        // Flight in full plus your half of the hotel; last month's flight and other budgets don't count.
        #expect(fixedBudgetSpending(expenses, in: week) == 350)
    }

    @Test func barLevelSteps() {
        #expect(BudgetBarLevel(used: 0) == .normal)
        #expect(BudgetBarLevel(used: 0.69) == .normal)
        #expect(BudgetBarLevel(used: 0.7) == .nearing)
        #expect(BudgetBarLevel(used: 0.85) == .close)
        #expect(BudgetBarLevel(used: 0.99) == .close)
        #expect(BudgetBarLevel(used: 1) == .over)
        #expect(BudgetBarLevel(used: 1.4) == .over)
    }
}


@MainActor
struct ExpenseSuggestionsTests {

    private let now = Date()

    private func daysAgo(_ n: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: -n, to: now)!
    }

    @Test func titleUsedTwiceBecomesASuggestion() {
        let expenses = [
            Expense(title: "Starbucks", amount: 6.5, date: daysAgo(2)),
            Expense(title: " starbucks ", amount: 6.5, date: daysAgo(1)),
            Expense(title: "Taxi", amount: 30, date: daysAgo(1)),
        ]
        let suggestions = ExpenseSuggestions.learn(from: expenses)
        #expect(suggestions.map(\.title) == ["starbucks"])
        #expect(suggestions.first?.count == 2)
        #expect(suggestions.first?.amount == 6.5)
    }

    @Test func usesTheMostCommonAmountOrTheLatest() {
        let common = ExpenseSuggestions.learn(from: [
            Expense(title: "Coffee", amount: 5, date: daysAgo(3)),
            Expense(title: "Coffee", amount: 5, date: daysAgo(2)),
            Expense(title: "Coffee", amount: 7, date: daysAgo(1)),
        ])
        #expect(common.first?.amount == 5)

        let allDifferent = ExpenseSuggestions.learn(from: [
            Expense(title: "Groceries", amount: 80, date: daysAgo(2)),
            Expense(title: "Groceries", amount: 95, date: daysAgo(1)),
        ])
        #expect(allDifferent.first?.amount == 95)
    }

    @Test func usesTheMostCommonBudget() {
        let food = ExpenseGroup(name: "Food")
        let treats = ExpenseGroup(name: "Treats")
        let suggestion = ExpenseSuggestions.learn(from: [
            Expense(title: "Starbucks", amount: 6, group: food, date: daysAgo(3)),
            Expense(title: "Starbucks", amount: 6, group: food, date: daysAgo(2)),
            Expense(title: "Starbucks", amount: 6, group: treats, date: daysAgo(1)),
        ]).first
        #expect(suggestion?.group?.name == "Food")
    }

    @Test func mostFrequentComesFirst() {
        let expenses = (0..<3).map { Expense(title: "Bus", amount: 4, date: daysAgo($0)) }
            + (0..<2).map { Expense(title: "Bakery", amount: 9, date: daysAgo($0)) }
        #expect(ExpenseSuggestions.learn(from: expenses).map(\.title) == ["Bus", "Bakery"])
    }

    @Test func matchesFromTwoLettersOnWordStarts() {
        let suggestions = ExpenseSuggestions.learn(from: [
            Expense(title: "Starbucks Reserve", amount: 9, date: daysAgo(2)),
            Expense(title: "Starbucks Reserve", amount: 9, date: daysAgo(1)),
        ])
        #expect(ExpenseSuggestions.matching("s", in: suggestions).isEmpty)
        #expect(ExpenseSuggestions.matching("st", in: suggestions).count == 1)
        #expect(ExpenseSuggestions.matching("res", in: suggestions).count == 1)
        #expect(ExpenseSuggestions.matching("starbucks reserve", in: suggestions).isEmpty)
    }

    @Test func usualForAMerchantNeedsOnlyOnePastUse() {
        let food = ExpenseGroup(name: "Food")
        let usual = ExpenseSuggestions.usual(for: "Countdown", in: [
            Expense(title: " countdown ", amount: 54, group: food, date: daysAgo(3)),
            Expense(title: "Countdown Ponsonby", amount: 20, date: daysAgo(1)),
        ])
        #expect(usual?.group?.name == "Food")
        #expect(usual?.count == 1)
    }

    @Test func usualForAMerchantUsesTheMostCommonBudget() {
        let food = ExpenseGroup(name: "Food")
        let treats = ExpenseGroup(name: "Treats")
        let usual = ExpenseSuggestions.usual(for: "Starbucks", in: [
            Expense(title: "Starbucks", amount: 6, group: food, date: daysAgo(3)),
            Expense(title: "Starbucks", amount: 6, group: food, date: daysAgo(2)),
            Expense(title: "Starbucks", amount: 6, group: treats, date: daysAgo(1)),
        ])
        #expect(usual?.group?.name == "Food")
    }

    @Test func usualForANewMerchantIsNil() {
        let expenses = [Expense(title: "Taxi", amount: 30, date: daysAgo(1))]
        #expect(ExpenseSuggestions.usual(for: "Countdown", in: expenses) == nil)
        #expect(ExpenseSuggestions.usual(for: "  ", in: expenses) == nil)
    }

    @Test func usualMatchesTheWalletMerchantAfterARename() throws {
        let food = ExpenseGroup(name: "Food")
        let shop = Expense(title: "Weekly shop", amount: 80, group: food, date: daysAgo(7))
        shop.sourceMerchant = "COUNTDOWN 1234 AUCKLAND"
        let usual = try #require(ExpenseSuggestions.usual(for: "countdown 1234  auckland", in: [shop]))
        #expect(usual.title == "Weekly shop")
        #expect(usual.group?.name == "Food")
    }

    @Test func usualPrefersTheMerchantOverATitleMatch() {
        let food = ExpenseGroup(name: "Food")
        let fun = ExpenseGroup(name: "Fun")
        let renamed = Expense(title: "Weekly shop", amount: 80, group: food, date: daysAgo(7))
        renamed.sourceMerchant = "Countdown"
        let typed = Expense(title: "Countdown", amount: 10, group: fun, date: daysAgo(1))
        let usual = ExpenseSuggestions.usual(for: "Countdown", in: [renamed, typed])
        #expect(usual?.title == "Weekly shop")
        #expect(usual?.group?.name == "Food")
    }

    @Test func historyKeepsThePaymentsOwnTitleAmountAndDate() throws {
        let food = ExpenseGroup(name: "Food")
        let paidAt = daysAgo(0)
        let draft = ExpenseDraft()
        draft.title = "Countdown"
        draft.amountText = "54.2"
        draft.currencyChosen = true
        draft.date = paidAt
        let usual = ExpenseSuggestions.usual(for: "Countdown", in: [
            Expense(title: "countdown", amount: 80, group: food, date: daysAgo(7)),
        ])
        draft.applyHistory(try #require(usual))
        #expect(draft.groupID == food.persistentModelID)
        #expect(draft.title == "Countdown")
        #expect(draft.amountText == "54.2")
        #expect(draft.date == paidAt)
        #expect(draft.isPersonal)
        #expect(draft.filledFrom == "Countdown")
    }
}


@MainActor
struct CustomSplitTests {

    @Test func youPaidAndFriendOwesACustomAmount() {
        let expense = Expense(title: "Dinner", amount: 80, friend: Friend(name: "Dani"), paidByMe: true, splitType: .custom)
        expense.customOwedAmount = 30
        #expect(expense.owedAmount == 30)
        #expect(expense.signedAmount == 30)
        #expect(expense.myShare == 50)
    }

    @Test func friendPaidAndYouOweACustomAmount() {
        let expense = Expense(title: "Tickets", amount: 120, friend: Friend(name: "Sam"), paidByMe: false, splitType: .custom)
        expense.customOwedAmount = 45
        #expect(expense.signedAmount == -45)
        #expect(expense.myShare == 45)
    }

    @Test func customAmountIsCappedAtTheExpense() {
        #expect(Expense.owedAmount(of: 50, splitType: .custom, customOwed: 70) == 50)
        #expect(Expense.owedAmount(of: 50, splitType: .custom, customOwed: nil) == 0)
    }

    @Test func draftNeedsAValidCustomAmount() {
        let draft = ExpenseDraft()
        draft.title = "Dinner"
        draft.amountText = "80"
        draft.isPersonal = false
        draft.friendID = Friend(name: "Dani").persistentModelID
        draft.splitType = .custom
        #expect(!draft.isValid)
        draft.customOwedText = "90"
        #expect(!draft.isValid)
        draft.customOwedText = "30"
        #expect(draft.isValid)
        #expect(draft.sharedShare == 50)
    }

    @Test func existingSplitsAreUnchanged() {
        #expect(Expense.myShare(of: 100, splitType: .equally, paidByMe: true) == 50)
        #expect(Expense.myShare(of: 100, splitType: .fullAmount, paidByMe: true) == 0)
        #expect(Expense.myShare(of: 100, splitType: .fullAmount, paidByMe: false) == 100)
    }
}

struct FriendRequestRoutingTests {

    @Test func usernamesAreNormalizedLikeTheServer() {
        #expect(FriendRequestService.normalizedUsername("@Cris_Pay ") == "cris_pay")
        #expect(FriendRequestService.normalizedUsername("dani") == "dani")
        #expect(FriendRequestService.normalizedUsername("  @@bea") == "bea")
    }

    @Test func friendRequestPushOpensTheRequests() {
        #expect(NotificationRoute(userInfo: ["type": "friendRequest"]) == .friendRequests)
        #expect(NotificationRoute(userInfo: ["type": "reminder"]) == .friends)
    }
}

@MainActor
struct SharedBudgetTests {

    @Test func savedBudgetsShowOnceTheSignInIsKnown() throws {
        let defaults = try #require(UserDefaults(suiteName: "sharedBudgetCache.\(UUID())"))
        let owner = UUID()
        let saved = [SharedBudget(id: UUID(), connectionID: UUID(), name: "Australia", limit: 500, period: .month)]
        SharedBudgetService.saveCache(saved, to: defaults, owner: owner)
        let service = SharedBudgetService(defaults: defaults)
        #expect(service.budgets.isEmpty)

        service.restoreCacheIfEmpty(owner: owner)
        #expect(service.budgets == saved)

        service.restoreCacheIfEmpty(owner: UUID())
        #expect(service.budgets == saved)
    }
    private let calendar = Calendar.current

    private func budget(limit: Decimal? = 600, period: BudgetPeriod = .month) -> SharedBudget {
        SharedBudget(id: UUID(), connectionID: UUID(), name: "Groceries", limit: limit, period: period)
    }

    private func expense(_ amount: Decimal, in budget: SharedBudget?, paidByMe: Bool, daysAgo: Int = 0, now: Date) -> Expense {
        let date = calendar.date(byAdding: .day, value: -daysAgo, to: now)!
        let expense = Expense(title: "Shop", amount: amount, friend: Friend(name: "Sam"), paidByMe: paidByMe, date: date)
        expense.sharedBudgetID = budget?.id
        return expense
    }

    @Test func noBudgetHoldsExpensesOutsideCurrentSharedBudgets() {
        let now = Date()
        let groceries = budget()
        let deleted = budget()
        let inBudget = expense(80, in: groceries, paidByMe: true, now: now)
        let plain = expense(40, in: nil, paidByMe: false, now: now)
        let orphaned = expense(20, in: deleted, paidByMe: true, now: now)

        let outside = expensesOutsideSharedBudgets([inBudget, plain, orphaned], budgets: [groceries])
        #expect(outside.map(\.amount) == [40, 20])
    }

    @Test func sharedBudgetExpensesAreSplitLikeAnyOther() {
        let now = Date()
        let groceries = budget()
        let inBudget = expense(80, in: groceries, paidByMe: true, now: now)
        let regular = expense(40, in: nil, paidByMe: false, now: now)

        #expect(inBudget.isInSharedBudget)
        #expect(inBudget.owedAmount == 40)
        #expect(!regular.isInSharedBudget)
        #expect([inBudget, regular].netBalance == 20)
        // The budget still counts the full amount.
        #expect(groceries.status(in: [inBudget], containing: now).spent == 80)
    }

    @Test func fullAmountsCountSplitByWhoPaid() {
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 15))!
        let groceries = budget()
        let expenses = [
            expense(84.2, in: groceries, paidByMe: true, now: now),
            expense(61.9, in: groceries, paidByMe: false, now: now),
            expense(30, in: nil, paidByMe: true, now: now),
            expense(50, in: budget(), paidByMe: true, now: now),
        ]

        let status = groceries.status(in: expenses, containing: now)

        #expect(status.spent == Decimal(string: "146.1"))
        #expect(status.paidByMe == Decimal(string: "84.2"))
        #expect(status.paidByFriend == Decimal(string: "61.9"))
        #expect(status.left == Decimal(string: "453.9"))
        #expect(!status.isOver)
    }

    @Test func withoutALimitItOnlyTracksSpending() {
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 15))!
        let trip = budget(limit: nil)
        let status = trip.status(in: [
            expense(30, in: trip, paidByMe: true, now: now),
            expense(90, in: trip, paidByMe: false, now: now),
        ], containing: now)

        #expect(status.spent == 120)
        #expect(status.left == nil)
        #expect(!status.isOver)
        #expect(status.myFraction == 0.25)
        #expect(status.friendFraction == 0.75)
    }

    @Test func sharedLimitKind() {
        var groceries = budget(limit: 400, period: .month)
        #expect(BudgetLimitKind.of(groceries) == .month)
        groceries.fixed = true
        #expect(BudgetLimitKind.of(groceries) == .total)
        #expect(BudgetLimitKind.of(budget(limit: nil)) == .none)
    }

    @Test func aFixedSharedBudgetCountsEveryTaggedExpense() {
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 3))!
        var trip = budget(limit: 1500)
        trip.fixed = true
        let expenses = [
            expense(540, in: trip, paidByMe: true, now: now),
            expense(425, in: trip, paidByMe: false, daysAgo: 40, now: now),
        ]

        let status = trip.status(in: expenses, containing: now)

        #expect(status.spent == 965)
        #expect(status.left == 535)
        #expect(trip.expenses(in: expenses, containing: now).count == 2)
    }

    @Test func onlyThisPeriodCounts() {
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 3))!
        let groceries = budget(limit: 100)
        let expenses = [
            expense(40, in: groceries, paidByMe: true, now: now),
            expense(500, in: groceries, paidByMe: true, daysAgo: 10, now: now),
        ]

        let status = groceries.status(in: expenses, containing: now)

        #expect(status.spent == 40)
        #expect(groceries.expenses(in: expenses, containing: now).count == 1)
    }

    @Test func overspendingIsCappedOnTheBar() {
        let now = Date()
        let groceries = budget(limit: 100)
        let status = groceries.status(in: [
            expense(80, in: groceries, paidByMe: true, now: now),
            expense(70, in: groceries, paidByMe: false, now: now),
        ], containing: now)

        #expect(status.isOver)
        #expect(status.myFraction == 0.8)
        #expect(abs(status.friendFraction - 0.2) < 0.0001)
    }

    @Test func periodsMatchTheServer() {
        #expect(SharedBudget.serverPeriod(.week) == "week")
        #expect(SharedBudget.period(fromServer: "year") == .year)
        #expect(SharedBudget.period(fromServer: "unknown") == .month)
    }

    @Test func budgetActivityReadsForBothSides() {
        let mine = Activity(type: .budgetCreated, expenseTitle: "Groceries", friendName: "Sam", amount: 600, paidByMe: true)
        #expect(mine.title == "You shared the budget \u{201C}Groceries\u{201D} with Sam.")
        let theirs = Activity(type: .budgetUpdated, expenseTitle: "Groceries", friendName: "Sam", amount: 650, paidByMe: true, performedByMe: false)
        #expect(theirs.title == "Sam changed the shared budget \u{201C}Groceries\u{201D}.")
        #expect(NotificationRoute(userInfo: ["type": "budgetCreated"]) == .activity)
    }
}

struct OnboardingProgressTests {
    @Test func showsOnlyOnAFreshInstall() {
        #expect(OnboardingProgress.shouldShowOnLaunch(completed: false, signedIn: false, hasLocalData: false))
        #expect(!OnboardingProgress.shouldShowOnLaunch(completed: true, signedIn: false, hasLocalData: false))
        #expect(!OnboardingProgress.shouldShowOnLaunch(completed: false, signedIn: true, hasLocalData: false))
        #expect(!OnboardingProgress.shouldShowOnLaunch(completed: false, signedIn: false, hasLocalData: true))
    }

    @Test func offlineHasTwoStepsAndSignedInThree() {
        let offline = OnboardingProgress.count(completed: true, signedIn: false, hasBudgets: true, hasLinkedFriend: false)
        #expect(offline.done == 2 && offline.total == 2)
        let online = OnboardingProgress.count(completed: true, signedIn: true, hasBudgets: false, hasLinkedFriend: true)
        #expect(online.done == 2 && online.total == 3)
    }

    @Test func applePaySummaryNeedsAPaymentToCountAsWorking() {
        let now = Date(timeIntervalSince1970: 100_000_000)
        let none = ApplePayCaptureStatus()
        #expect(OnboardingProgress.applePaySummary(status: none, openedSetup: false, now: now) == "Skipped")
        #expect(OnboardingProgress.applePaySummary(status: none, openedSetup: true, now: now) == "Waiting for a payment")
        let recent = ApplePayCaptureStatus(lastDate: now.addingTimeInterval(-60), lastMerchant: "Countdown")
        #expect(OnboardingProgress.applePaySummary(status: recent, openedSetup: false, now: now) == "Working")
    }

    @Test func newBudgetsTakeUnusedColoursFirst() {
        let names = OnboardingProgress.colorNames(forNew: 2, used: ["blue", nil, "green"], existingCount: 3)
        #expect(names == ["orange", "purple"])
    }
}

struct SecuritySettingsTests {
    @Test func locksOnlyAfterTheChosenDelay() {
        let left = Date(timeIntervalSince1970: 1_000)
        #expect(AppLock.shouldLock(backgroundedAt: left, now: left.addingTimeInterval(1), delaySeconds: 0))
        #expect(!AppLock.shouldLock(backgroundedAt: left, now: left.addingTimeInterval(59), delaySeconds: 60))
        #expect(AppLock.shouldLock(backgroundedAt: left, now: left.addingTimeInterval(60), delaySeconds: 60))
        #expect(!AppLock.shouldLock(backgroundedAt: nil, now: left, delaySeconds: 300))
    }

    @Test func notificationSummaryCountsSwitchesThatAreOn() throws {
        let defaults = try #require(UserDefaults(suiteName: "NotificationSummaryTests"))
        defaults.removePersistentDomain(forName: "NotificationSummaryTests")
        #expect(NotificationSummary.text(enabled: false, defaults: defaults) == "Off")
        #expect(NotificationSummary.text(enabled: true, defaults: defaults) == "On")
        defaults.set(false, forKey: NotificationService.remindersKey)
        #expect(NotificationSummary.text(enabled: true, defaults: defaults) == "6 of 7 on")
    }
}
