import SwiftUI
import SwiftData
import Charts

/// Opened from the budget card: where the period is heading, what needs attention, what's going well,
/// and how recent periods compared with the budget. Everything is calculated on the device.
struct InsightsView: View {
    let range: BudgetPeriod
    let offset: Int

    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Expense.date, order: .reverse) private var expenses: [Expense]
    @Query private var budgets: [Budget]
    @Query(sort: \ExpenseGroup.name) private var groups: [ExpenseGroup]

    private static let historyCount = 4
    private static let chartCount = 6

    var body: some View {
        // Every period on this screen comes from one read of the expenses.
        let spending = SpendingIndex(expenses)
        let sortedGroups = BudgetOrder.sorted(groups)
        let periods = ((offset - max(Self.chartCount, Self.historyCount + 1) + 1)...offset).map {
            budgetOverview(spending: spending, budgets: budgets, groups: sortedGroups, period: range, offset: $0)
        }
        let current = periods[periods.count - 1]
        let history = Array(periods.suffix(Self.historyCount + 1).dropLast())
        let insights = budgetInsights(current, history: history, spending: spending)
        let attention = insights.filter { $0.kind == .attention }
        let good = insights.filter { $0.kind == .good }

        let hasData = current.totalSpent > 0 || history.contains { $0.totalSpent > 0 }

        List {
            if !hasData && insights.isEmpty {
                Section {
                    ContentUnavailableView(
                        "Not enough data yet",
                        systemImage: "chart.bar.xaxis",
                        description: Text("Add a few expenses and set limits on your budgets. Insights appear here as your spending builds up.")
                    )
                }
                .dbCardRow()
            }

            if let forecast = budgetForecast(current) {
                Section {
                    ForecastCard(overview: current, forecast: forecast)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
            }

            if !attention.isEmpty {
                Section {
                    ForEach(attention) { insight in
                        InsightRow(insight: insight) { limit in
                            if let group = insight.group {
                                setGroupLimit(limit, per: range, for: group, budgets: budgets, in: modelContext)
                            }
                        }
                    }
                } header: {
                    SectionLabel("Needs attention")
                }
                .dbCardRow()
            }

            if !good.isEmpty {
                Section {
                    ForEach(good) { insight in
                        InsightRow(insight: insight, onApply: nil)
                    }
                } header: {
                    SectionLabel("Going well")
                }
                .dbCardRow()
            }

            Section {
                trendChart(current: current, periods: periods)
                    .frame(height: 160)
                    .padding(.vertical, 8)
            } header: {
                SectionLabel("Last \(Self.chartCount) \(range.rawValue.lowercased())s")
            } footer: {
                Text("Calculated on your phone from your own expenses and budgets. Nothing is sent anywhere.")
            }
            .dbCardRow()
        }
        .dbScreenBackground()
        .navigationTitle("Insights")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func trendChart(current: BudgetOverview, periods: [BudgetOverview]) -> some View {
        let periods = Array(periods.suffix(Self.chartCount))
        let limit = current.totalLimit.map { Double(truncating: $0 as NSDecimalNumber) }
        return Chart {
            ForEach(periods, id: \.offset) { period in
                // Against the budget line: only what counts toward the limit.
                let spent = Double(truncating: (period.totalLimit == nil ? period.totalSpent : period.limitedSpent) as NSDecimalNumber)
                let isOver = (period.totalLeft ?? 0) < 0
                BarMark(
                    x: .value("Period", range.label(for: period.interval)),
                    y: .value("Spent", spent)
                )
                .foregroundStyle(isOver ? Color.dbNegative : Color.dbAccent)
                .opacity(period.offset == offset ? 1 : 0.45)
                .clipShape(RoundedRectangle(cornerRadius: DBMetrics.smallRadius, style: .continuous))
            }
            if let limit {
                RuleMark(y: .value("Budget", limit))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                    .foregroundStyle(Color.dbMuted)
            }
        }
        .chartXAxis {
            AxisMarks { value in
                AxisValueLabel {
                    if let label = value.as(String.self) {
                        Text(label.components(separatedBy: " – ").first ?? label)
                            .font(.caption2)
                    }
                }
            }
        }
    }
}

private struct ForecastCard: View {
    let overview: BudgetOverview
    let forecast: BudgetForecast

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(overview.isPast ? "Result" : "Forecast")
                .font(.subheadline)
                .opacity(0.85)
            Text(headline)
                .font(.title.weight(.black))
                .dbNumberStyle()
                .fixedSize(horizontal: false, vertical: true)
            Text(detail)
                .font(.subheadline)
                .opacity(0.92)
            if let allowance = forecast.allowance {
                Text("To finish on budget, keep it under \(allowance.formatted(.currency(code: AppCurrency.code))) a \(forecast.allowanceUnit).")
                    .font(.subheadline.weight(.semibold))
                    .padding(.top, 2)
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DBMetrics.cardPadding)
        .background(Color.dbBrand, in: RoundedRectangle(cornerRadius: DBMetrics.cardRadius, style: .continuous))
    }

    private var headline: String {
        let amount = abs(forecast.overBy).formatted(.currency(code: AppCurrency.code))
        if overview.isPast {
            if forecast.overBy > 0 {
                return "\(amount) over budget"
            }
            return "\(amount) under budget"
        }
        if forecast.overBy > 0 {
            return "On pace to go \(amount) over"
        }
        return "On track, \(amount) to spare"
    }

    private var detail: String {
        if overview.isPast {
            return "You spent \(forecast.projected.formatted(.currency(code: AppCurrency.code))) of \((overview.totalLimit ?? 0).formatted(.currency(code: AppCurrency.code)))."
        }
        return "At your current pace you'll spend about \(forecast.projected.formatted(.currency(code: AppCurrency.code))) by the end of the \(overview.period.rawValue.lowercased())."
    }
}

private struct InsightRow: View {
    let insight: BudgetInsight
    let onApply: ((Decimal) -> Void)?

    var body: some View {
        HStack(alignment: .top, spacing: DBMetrics.rowSpacing) {
            if let group = insight.group {
                GroupIcon(group: group, size: 32)
            } else {
                IconBadge(systemName: insight.kind == .good ? "lightbulb.fill" : "exclamationmark.triangle.fill")
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(insight.title)
                    .font(.subheadline.weight(.bold))
                Text(insight.detail)
                    .font(.subheadline)
                    .foregroundStyle(Color.dbMuted)
                if let suggested = insight.suggestedLimit, let onApply {
                    Button("Set limit to \(suggested.formatted(.currency(code: AppCurrency.code)))", systemImage: "slider.horizontal.3") {
                        onApply(suggested)
                    }
                    .dbSecondaryButton()
                    .padding(.top, 2)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

private struct IconBadge: View {
    let systemName: String

    var body: some View {
        Image(systemName: systemName)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.tint)
            .frame(width: 32, height: 32)
            .background(Color.dbAccent.opacity(0.15), in: RoundedRectangle.dbTile(size: 32))
    }
}
