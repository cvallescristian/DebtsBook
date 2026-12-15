import SwiftUI
import SwiftData

/// First-time budget setup in three steps: pick groups, give each a limit, see the total.
struct BudgetSetupView: View {

    private struct Draft: Identifiable {
        let name: String
        var existing: ExpenseGroup?
        var amount = ""
        var kind: BudgetLimitKind = .week
        var id: String { name }
    }

    private static let suggestions = ["Food", "Groceries", "Transport", "Home", "Going out", "Free to spend", "Health", "Subscriptions"]

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \ExpenseGroup.name) private var groups: [ExpenseGroup]
    @Query private var budgets: [Budget]
    @State private var step = 1
    @State private var picked: [String] = []
    @State private var drafts: [Draft] = []
    @State private var customName = ""
    @FocusState private var customFocused: Bool
    @FocusState private var amountFocus: String?

    private var options: [String] {
        var names = groups.map(\.name)
        for suggestion in Self.suggestions where !names.contains(where: { $0.caseInsensitiveCompare(suggestion) == .orderedSame }) {
            names.append(suggestion)
        }
        return names + picked.filter { !names.contains($0) }
    }

    private var weeklyTotal: Decimal {
        drafts.compactMap { draft in
            guard let period = draft.kind.period else { return nil }
            return ExpenseDraft.parse(draft.amount).map { BudgetPeriod.week.convert($0, from: period) }
        }
        .reduce(0, +)
    }

    /// Fixed totals picked in setup. Shown apart: they aren't part of the weekly amount.
    private var fixedTotal: Decimal {
        drafts.filter { $0.kind == .total }.compactMap { ExpenseDraft.parse($0.amount) }.reduce(0, +)
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                ProgressView(value: Double(step), total: 3)
                    .tint(.dbAccent)
                switch step {
                case 1: pickStep
                case 2: limitStep
                default: summaryStep
                }
            }
            .padding()
            .frame(maxHeight: .infinity, alignment: .top)
            .background(Color.dbBackground)
            .navigationTitle("Step \(step) of 3")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") {
                        amountFocus = nil
                        customFocused = false
                    }
                    .fontWeight(.semibold)
                }
                ToolbarItem(placement: .cancellationAction) {
                    if step == 1 {
                        Button("Cancel") {
                            dismiss()
                        }
                    } else {
                        Button("Back") {
                            step -= 1
                        }
                    }
                }
            }
        }
        .presentationBackground(Color.dbBackground)
    }

    private var pickStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("What do you spend on?")
                .font(.title.weight(.heavy))
            Text("Pick the budgets you want to track. You can change them anytime.")
                .foregroundStyle(Color.dbMuted)
            ScrollView {
                FlowLayout(spacing: 8) {
                    ForEach(options, id: \.self) { name in
                        let isOn = picked.contains(name)
                        Button {
                            if isOn {
                                picked.removeAll { $0 == name }
                            } else {
                                picked.append(name)
                            }
                        } label: {
                            Label(name, systemImage: GroupStyle.defaultIconName(for: name))
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 14)
                                .frame(minHeight: 44)
                                .foregroundStyle(isOn ? Color.dbBackground : Color.dbInk)
                                .background(isOn ? Color.dbInk : Color.dbSurface, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isOn ? [.isSelected] : [])
                    }
                }
                HStack {
                    TextField("Your own budget", text: $customName)
                        .focused($customFocused)
                        .submitLabel(.done)
                        .onSubmit(addCustom)
                        .authFieldStyle()
                        .padding(.horizontal, -16)
                    Button("Add", systemImage: "plus", action: addCustom)
                        .dbSecondaryButton()
                        .disabled(customName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .padding(.top, 8)
            }
            primaryButton("Next", disabled: picked.isEmpty) {
                drafts = picked.map { name in
                    let existing = groups.first { $0.name == name }
                    var draft = Draft(name: name, existing: existing)
                    if let existing, let fixed = existing.fixedLimit {
                        draft.amount = "\(fixed)"
                        draft.kind = .total
                    } else if let existing, let rhythm = BudgetRhythm.get(for: existing), let amount = groupLimit(for: existing, period: rhythm, budgets: budgets) {
                        draft.amount = "\(amount)"
                        draft.kind = BudgetLimitKind(period: rhythm)
                    }
                    return draft
                }
                step = 2
            }
        }
    }

    private var limitStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Set a limit for each")
                .font(.title.weight(.heavy))
            Text("Per week, month or year, or one total for something like a trip.")
                .foregroundStyle(Color.dbMuted)
            ScrollView {
                VStack(spacing: 12) {
                    ForEach($drafts) { $draft in
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Label(draft.name, systemImage: GroupStyle.defaultIconName(for: draft.name))
                                    .font(.body.weight(.semibold))
                                Spacer()
                                if draft.kind != .none {
                                    TextField("$0.00", text: $draft.amount)
                                        .dbAmountField()
                                        .frame(maxWidth: 150)
                                        .focused($amountFocus, equals: draft.name)
                                        .accessibilityLabel("\(draft.name) limit")
                                }
                            }
                            BudgetLimitPicker(kind: $draft.kind)
                            if let line = hintLine(for: draft) {
                                Text(line)
                                    .font(.subheadline)
                                    .monospacedDigit()
                                    .foregroundStyle(Color.dbMuted)
                                    .contentTransition(.numericText())
                            }
                        }
                        .padding(DBMetrics.cardPadding)
                        .background(Color.dbSurface, in: RoundedRectangle(cornerRadius: DBMetrics.cardRadius, style: .continuous))
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            primaryButton("Next", disabled: false) {
                amountFocus = nil
                step = 3
            }
        }
    }

    private var summaryStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Your budget")
                .font(.title.weight(.heavy))
            SummaryCard(label: "You can spend", amount: weeklyTotal, chip: "a week") {
                Text("About \(BudgetPeriod.month.convert(weeklyTotal, from: .week).formatted(.currency(code: AppCurrency.code))) a month · \((weeklyTotal / 7).roundedToCents.formatted(.currency(code: AppCurrency.code))) a day")
                    .font(.subheadline)
            }
            if fixedTotal > 0 {
                Text("Plus \(fixedTotal.formatted(.currency(code: AppCurrency.code))) in fixed budgets, counted on their own.")
                    .font(.subheadline.weight(.semibold))
            }
            Text("Expenses you add go into these budgets. The Expenses tab shows what's left, and Insights tells you how you're doing.")
                .foregroundStyle(Color.dbMuted)
            Spacer()
            primaryButton("Done", disabled: false, action: finish)
        }
    }

    /// What the choice means: the other periods for a repeating amount, or a plain line otherwise.
    private func hintLine(for draft: Draft) -> String? {
        switch draft.kind {
        case .none:
            return "No limit, it just tracks spending."
        case .total:
            return "One total from today. It doesn't repeat."
        case .week, .month, .year:
            return budgetConversionLine(ExpenseDraft.parse(draft.amount), kind: draft.kind)
        }
    }

    private func primaryButton(_ title: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(disabled)
    }

    private func addCustom() {
        let name = customName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        if !picked.contains(name) {
            picked.append(name)
        }
        customName = ""
        customFocused = false
    }

    private func finish() {
        var created: [ExpenseGroup] = []
        for draft in drafts {
            let group: ExpenseGroup
            if let existing = draft.existing {
                group = existing
            } else {
                group = ExpenseGroup(name: draft.name)
                group.iconName = GroupStyle.defaultIconName(for: draft.name)
                group.colorName = GroupStyle.nextColorName(existing: groups + created)
                DataStore.insert(group, into: modelContext)
                created.append(group)
            }
            if draft.kind != .none, let amount = ExpenseDraft.parse(draft.amount), amount > 0 {
                applyLimit(draft.kind, amount: amount, start: group.fixedStart ?? Date(), to: group, budgets: budgets, in: modelContext)
            }
        }
        DataStore.commit(modelContext)
        dismiss()
    }
}

/// Wraps chips onto new lines.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > width && x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: width == .infinity ? x : width, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX && x > bounds.minX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
