import SwiftUI
import SwiftData

/// No limit · Repeating · Limited, the one limit choice on every budget screen. Repeating then
/// picks every week, month or year; switching away and back keeps that pick.
struct BudgetLimitPicker: View {
    @Binding var kind: BudgetLimitKind
    @State private var lastPeriod: BudgetPeriod = .week

    private enum Mode: CaseIterable {
        case none, repeating, limited

        var title: String {
            switch self {
            case .none: return "No limit"
            case .repeating: return "Repeating"
            case .limited: return "Limited"
            }
        }
    }

    private var mode: Binding<Mode> {
        Binding {
            if kind == .none {
                return .none
            }
            if kind == .total {
                return .limited
            }
            return .repeating
        } set: { mode in
            switch mode {
            case .none: kind = .none
            case .repeating: kind = BudgetLimitKind(period: lastPeriod)
            case .limited: kind = .total
            }
        }
    }

    private var period: Binding<BudgetPeriod> {
        Binding {
            kind.period ?? lastPeriod
        } set: { period in
            lastPeriod = period
            kind = BudgetLimitKind(period: period)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Limit", selection: mode) {
                ForEach(Mode.allCases, id: \.self) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("limitKind")
            if let current = kind.period {
                Picker("Repeats every", selection: period) {
                    ForEach(BudgetPeriod.allCases, id: \.self) { period in
                        Text(period.rawValue).tag(period)
                    }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("limitPeriod")
                .onAppear { lastPeriod = current }
            }
        }
    }
}

/// What the Budget screen creates or changes.
enum BudgetEditorTarget {
    /// A new budget. `friend` pre-picks who it's shared with (from their page).
    case new(friend: Friend?)
    case personal(ExpenseGroup)
    case shared(SharedBudget)
}

/// The one screen for creating and editing any budget: personal, fixed or shared with a friend.
/// Name and style, who it's with, and the limit (none, per week / month / year, or a total).
struct BudgetEditorSheet: View {
    let target: BudgetEditorTarget
    /// Offer "With a friend" on a new budget. Off where only a personal budget makes sense (Add Expense).
    var allowsSharing = true
    /// Pick the first connected friend on a new budget (the welcome setup's "Share a budget").
    var prefersShared = false
    var onFinish: (_ deleted: Bool) -> Void = { _ in }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Friend.name) private var friends: [Friend]
    @Query private var groups: [ExpenseGroup]
    @Query private var budgets: [Budget]
    @Query private var expenses: [Expense]
    @State private var name = ""
    @State private var colorName: String?
    @State private var iconName: String? = GroupStyle.fallbackIconName
    /// Once the user picks an icon themselves, stop replacing it as they type the name.
    @State private var iconChosenManually = false
    @State private var kind: BudgetLimitKind = .week
    @State private var amountText = ""
    @State private var start = Date()
    @State private var friendID: PersistentIdentifier?
    @State private var loaded = false
    @State private var isSaving = false
    @State private var showingDeleteConfirmation = false
    @State private var didDelete = false
    @State private var paysInOtherCurrency = false
    @State private var currencyCode = BudgetEditorSheet.suggestedCurrency
    @State private var feeText = ""
    @State private var addingLabel = false
    @State private var editingLabel: BudgetLabel?
    @FocusState private var focused: Bool
    private var service = SharedBudgetService.shared

    init(target: BudgetEditorTarget, allowsSharing: Bool = true, prefersShared: Bool = false, onFinish: @escaping (_ deleted: Bool) -> Void = { _ in }) {
        self.target = target
        self.allowsSharing = allowsSharing
        self.prefersShared = prefersShared
        self.onFinish = onFinish
    }

    private var isNew: Bool {
        if case .new = target {
            return true
        }
        return false
    }

    private var connectedFriends: [Friend] {
        friends.filter { $0.linkedUserID != nil && $0.connectionID != nil }
    }

    /// Who a shared budget is with: the existing budget's friend, or the one picked.
    private var sharedFriend: Friend? {
        switch target {
        case .shared(let budget):
            return connectedFriends.first { $0.connectionID == budget.connectionID }
        case .new:
            return connectedFriends.first { $0.persistentModelID == friendID }
        case .personal:
            return nil
        }
    }

    private var isShared: Bool {
        if case .shared = target {
            return true
        }
        return sharedFriend != nil
    }

    private var amount: Decimal? {
        guard let value = ExpenseDraft.parse(amountText), value > 0 else { return nil }
        return value
    }

    private var isValid: Bool {
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        guard !paysInOtherCurrency || feePercent != nil else { return false }
        return kind == .none || amount != nil
    }

    /// A first pick that isn't the home currency.
    private static var suggestedCurrency: String {
        AppCurrency.code == "AUD" ? "USD" : "AUD"
    }

    /// 0 when empty; nil when it isn't a percentage under 100.
    private var feePercent: Decimal? {
        guard !feeText.trimmingCharacters(in: .whitespaces).isEmpty else { return 0 }
        guard let value = ExpenseDraft.parse(feeText), value >= 0, value < 100 else { return nil }
        return value
    }

    /// What's saved: nil for the home currency.
    private var savedCurrency: (code: String?, fee: Decimal?) {
        guard paysInOtherCurrency, currencyCode != AppCurrency.code else { return (nil, nil) }
        let fee = feePercent ?? 0
        return (currencyCode, fee > 0 ? fee : nil)
    }

    private var title: String {
        switch target {
        case .new:
            return isShared ? "New Shared Budget" : "New Budget"
        case .personal:
            return "Edit Budget"
        case .shared:
            return "Edit Shared Budget"
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                GroupStylePreview(name: name, colorName: colorName, iconName: iconName)
                    .dbCardRow()

                TextField("Name, e.g. Groceries", text: $name)
                    .textInputAutocapitalization(.words)
                    .accessibilityIdentifier("budgetName")
                    .dbCardRow()

                withSection

                Section {
                    BudgetLimitPicker(kind: $kind)
                    if kind != .none {
                        LabeledContent(kind.amountLabel) {
                            TextField("$0.00", text: $amountText)
                                .dbAmountField()
                                .frame(maxWidth: 170)
                                .focused($focused)
                                .accessibilityIdentifier("budgetAmount")
                        }
                    }
                    if kind == .total && !isShared {
                        DatePicker("Counts from", selection: $start, displayedComponents: .date)
                    }
                } header: {
                    SectionLabel("Limit")
                } footer: {
                    Text(limitHint)
                }
                .dbCardRow()

                currencySection

                if case .personal(let group) = target {
                    labelsSection(group)
                }

                GroupStyleSections(name: name, colorName: $colorName, iconName: iconBinding)

                if !isNew {
                    Section {
                        Button(role: .destructive) {
                            showingDeleteConfirmation = true
                        } label: {
                            DestructiveLabel(isShared ? "Delete Shared Budget" : "Delete Budget", systemImage: "trash")
                        }
                    } footer: {
                        Text(isShared ? "Deletes it for both of you. The expenses stay." : "Its expenses stay, but won't be in a budget anymore.")
                    }
                    .dbCardRow()
                }
            }
            .dbScreenBackground()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button("Save") {
                            Task { await save() }
                        }
                        .fontWeight(.semibold)
                        .disabled(!isValid)
                    }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") {
                        focused = false
                    }
                    .fontWeight(.semibold)
                }
            }
            .confirmationModal(
                isPresented: $showingDeleteConfirmation,
                title: "Delete \(name.isEmpty ? "this budget" : name)?",
                message: isShared ? "It's removed for both of you. Its expenses stay as normal shared expenses." : "Its expenses stay, but won't be in a budget anymore.",
                confirmLabel: "Delete",
                successMessage: "Budget deleted",
                onConfirm: { await delete() },
                onDismiss: {
                    if didDelete {
                        onFinish(true)
                        dismiss()
                    }
                }
            )
        }
        .presentationBackground(Color.dbBackground)
        .onAppear(perform: load)
        .onChange(of: name) {
            if !iconChosenManually {
                iconName = GroupStyle.defaultIconName(for: name)
            }
        }
    }

    // MARK: Labels

    /// Labels change right away (like the label sheet elsewhere), not on Save.
    private func labelsSection(_ group: ExpenseGroup) -> some View {
        Section {
            ForEach(group.sortedLabels) { label in
                Button {
                    editingLabel = label
                } label: {
                    HStack(spacing: 10) {
                        Circle()
                            .fill(label.color)
                            .frame(width: 12, height: 12)
                        Text(label.name)
                            .foregroundStyle(Color.dbInk)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Color.dbMuted)
                    }
                }
            }
            .onMove { from, to in
                var ordered = group.sortedLabels
                ordered.move(fromOffsets: from, toOffset: to)
                for (index, label) in ordered.enumerated() where label.sortOrder != index {
                    label.sortOrder = index
                }
                DataStore.commit(modelContext)
            }
            Button("Add Label", systemImage: "plus") {
                addingLabel = true
            }
            .accessibilityIdentifier("editorAddLabel")
        } header: {
            SectionLabel("Labels")
        } footer: {
            Text(group.sortedLabels.isEmpty ? "Split this budget into parts, like Clothes or Fun, to see what you spend on each. Its limit stays the same." : "Touch and hold to reorder. Deleting a label keeps its expenses.")
        }
        .dbCardRow()
        .sheet(isPresented: $addingLabel) {
            LabelEditorSheet(group: group)
        }
        .sheet(item: $editingLabel) { label in
            LabelEditorSheet(group: group, label: label)
        }
    }

    // MARK: With

    @ViewBuilder
    private var withSection: some View {
        switch target {
        case .shared:
            if let friend = sharedFriend {
                Section {
                    friendLabel(friend)
                } footer: {
                    sharedFooter
                }
                .dbCardRow()
            }
        case .new:
            if allowsSharing && AuthService.shared.isSignedIn && !connectedFriends.isEmpty {
                Section {
                    Picker("With", selection: $friendID) {
                        Text("Just me").tag(PersistentIdentifier?.none)
                        ForEach(connectedFriends) { friend in
                            Text(friend.name).tag(Optional(friend.persistentModelID))
                        }
                    }
                    .accessibilityIdentifier("budgetWith")
                } footer: {
                    if isShared {
                        sharedFooter
                    } else {
                        Text("Pick a connected friend to plan it together.")
                    }
                }
                .dbCardRow()
            }
        case .personal:
            EmptyView()
        }
    }

    private func friendLabel(_ friend: Friend) -> some View {
        LabeledContent("With") {
            HStack(spacing: 8) {
                FriendAvatar(name: friend.name, photoData: friend.displayPhoto, iconName: friend.iconName, size: 28)
                Text(friend.name)
            }
        }
    }

    @ViewBuilder
    private var sharedFooter: some View {
        if let error = service.lastError {
            Text(error).foregroundStyle(Color.dbNegative)
        } else {
            Text("\(sharedFriend?.name ?? "Your friend") sees it straight away and can add to it or change it. Its expenses don't change what you owe each other.")
        }
    }

    // MARK: Currency

    private var currencySection: some View {
        Section {
            Toggle("Paid in another currency", isOn: $paysInOtherCurrency)
                .accessibilityIdentifier("budgetOtherCurrency")
            if paysInOtherCurrency {
                Picker("Currency", selection: $currencyCode) {
                    ForEach(CurrencyConversion.allCodes.filter { $0 != AppCurrency.code }, id: \.self) { code in
                        Text("\(code) · \(AppCurrency.name(for: code))").tag(code)
                    }
                }
                .accessibilityIdentifier("budgetCurrency")
                LabeledContent("Card or cash fee %") {
                    TextField("0", text: $feeText)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .monospacedDigit()
                        .focused($focused)
                        .frame(maxWidth: 120)
                        .accessibilityIdentifier("budgetFee")
                }
            }
        } header: {
            SectionLabel("Currency")
        } footer: {
            Text(currencyHint)
                .foregroundStyle(feePercent == nil ? Color.dbNegative : Color.dbMuted)
        }
        .dbCardRow()
    }

    private var currencyHint: String {
        let home = AppCurrency.code
        guard paysInOtherCurrency else {
            return "For a trip: expenses start in that currency and are saved in \(home)."
        }
        if feePercent == nil {
            return "The fee needs to be a percentage under 100."
        }
        return "Expenses start in \(currencyCode) and are saved in \(home) with the day's rate plus the fee. You can switch the currency on any expense. The limit stays in \(home)."
    }

    // MARK: Limit

    private var limitHint: String {
        switch kind {
        case .none:
            return isShared ? "No limit. It just tracks what you spend together." : "No limit. It just tracks what you spend."
        case .total:
            if isShared {
                return "One total that doesn't repeat, like a trip. Every expense either of you puts in it counts."
            }
            return "One total that doesn't repeat, like a trip. Just me expenses in it count from this date. It isn't part of your weekly total."
        case .week, .month, .year:
            return budgetConversionLine(amount, kind: kind) ?? "Resets every \(kind.title.lowercased())."
        }
    }

    // MARK: Load and save

    private func load() {
        guard !loaded else { return }
        loaded = true
        service.lastError = nil
        switch target {
        case .new(let friend):
            colorName = GroupStyle.nextColorName(existing: groups)
            if let friend {
                friendID = friend.persistentModelID
            } else if prefersShared {
                friendID = connectedFriends.first?.persistentModelID
            }
        case .personal(let group):
            name = group.name
            colorName = group.colorName
            iconName = group.iconName
            iconChosenManually = group.iconName != nil
            kind = BudgetLimitKind.of(group, budgets: budgets)
            loadCurrency(group.spendCurrency)
            start = group.fixedStart ?? Date()
            let current: Decimal?
            if let fixed = group.fixedLimit {
                current = fixed
            } else if let period = kind.period {
                current = groupLimit(for: group, period: period, budgets: budgets)
            } else {
                current = nil
            }
            amountText = current.map(ExpenseDraft.text(for:)) ?? ""
        case .shared(let budget):
            name = budget.name
            colorName = budget.displayColorName
            iconName = budget.displayIconName
            iconChosenManually = budget.iconName != nil
            kind = BudgetLimitKind.of(budget)
            loadCurrency(budget.spendCurrency)
            amountText = budget.limit.map(ExpenseDraft.text(for:)) ?? ""
        }
    }

    private func loadCurrency(_ currency: BudgetCurrency?) {
        guard let currency else { return }
        paysInOtherCurrency = true
        currencyCode = currency.code
        feeText = currency.feePercent.map(ExpenseDraft.text(for:)) ?? ""
    }

    private var iconBinding: Binding<String?> {
        Binding(
            get: { iconName },
            set: {
                iconName = $0
                iconChosenManually = true
            }
        )
    }

    private func save() async {
        guard isValid else { return }
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        let limit = kind == .none ? nil : amount
        let currency = savedCurrency
        switch target {
        case .shared(let budget):
            isSaving = true
            defer { isSaving = false }
            let period = kind.period ?? budget.period
            guard await service.update(budget, name: trimmed, limit: limit, period: period, isFixed: kind == .total, iconName: iconName, colorName: colorName, currencyCode: currency.code, feePercent: currency.fee) else { return }
        case .new:
            if let friend = sharedFriend {
                isSaving = true
                defer { isSaving = false }
                guard await service.create(name: trimmed, limit: limit, period: kind.period ?? .month, isFixed: kind == .total, iconName: iconName, colorName: colorName, currencyCode: currency.code, feePercent: currency.fee, with: friend) != nil else { return }
            } else {
                let group = ExpenseGroup(name: trimmed)
                group.colorName = colorName
                group.iconName = iconName
                group.currencyCode = currency.code
                group.feePercent = currency.fee
                DataStore.insert(group, into: modelContext)
                applyLimit(kind, amount: limit, start: start, to: group, budgets: [], in: modelContext)
            }
        case .personal(let group):
            if trimmed != group.name {
                renameBudget(group, to: trimmed)
            }
            group.colorName = colorName
            group.iconName = iconName
            group.currencyCode = currency.code
            group.feePercent = currency.fee
            DataStore.commit(modelContext)
            applyLimit(kind, amount: limit, start: start, to: group, budgets: budgets, in: modelContext)
        }
        onFinish(false)
        dismiss()
    }

    private func delete() async -> Bool {
        switch target {
        case .new:
            return false
        case .personal(let group):
            deleteGroup(group, budgets: budgets, expenses: expenses, in: modelContext)
        case .shared(let budget):
            guard await service.delete(budget) else { return false }
            // The server clears the tag on its expenses; mirror it now instead of waiting for a pull.
            for expense in expenses where expense.sharedBudgetID == budget.id {
                expense.sharedBudgetID = nil
            }
            DataStore.commit(modelContext)
        }
        didDelete = true
        return true
    }
}
