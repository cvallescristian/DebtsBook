import SwiftUI
import SwiftData

/// The New / Edit Expense form, top to bottom in the order you think: what, how much, who, which budget.
/// Date and note stay small. New Expense also passes learned suggestions.
struct ExpenseForm: View {
    /// The big amount grows with the text size, but only so far: it's already the largest thing on screen.
    @ScaledMetric(relativeTo: .largeTitle) private var amountSize: CGFloat = 52
    @ScaledMetric(relativeTo: .title) private var symbolSize: CGFloat = 30

    enum Field: Hashable {
        case title, amount, note, customOwed, rate, fee
    }

    @Bindable var draft: ExpenseDraft
    let friends: [Friend]
    let groups: [ExpenseGroup]
    var suggestions: [ExpenseSuggestion] = []
    var warnings: [String] = []
    var focus: FocusState<Field?>.Binding

    @State private var showingGroupNew = false
    @State private var addingLabelTo: ExpenseGroup?
    @State private var showsNote = false
    @State private var isFetchingRate = false

    private var matches: [ExpenseSuggestion] {
        guard focus.wrappedValue == .title else { return [] }
        return ExpenseSuggestions.matching(draft.title, in: suggestions)
    }

    private var selectedFriend: Friend? {
        friends.first { $0.persistentModelID == draft.friendID }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            titleField
            if !matches.isEmpty {
                suggestionList
                    .padding(.top, 6)
            } else if draft.trimmedTitle.isEmpty && !suggestions.isEmpty {
                recentChips
                    .padding(.top, 10)
            }

            currencyMenu
                .frame(maxWidth: .infinity)
                .padding(.top, 18)
            amountField
            if let suggested = suggestedCurrency {
                useBudgetCurrencyButton(suggested)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 4)
            }
            if let code = draft.currencyCode {
                conversion(code)
                    .padding(.top, 8)
            }
            if let filledFrom = draft.filledFrom {
                Text("Filled from your usual \(filledFrom). Change anything.")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tint)
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
            }

            // Signed out, only "Just me" (an older shared expense still shows its friend when edited).
            if AuthService.shared.isSignedIn || !draft.isPersonal {
                kindToggle
                    .padding(.top, 16)
            }

            if !draft.isPersonal {
                SectionLabel("With")
                    .padding(.top, 18)
                    .padding(.bottom, 8)
                friendPicker
                if let selectedFriend {
                    SectionLabel("Split")
                        .padding(.top, 18)
                        .padding(.bottom, 8)
                    VStack(spacing: 0) {
                        SplitOptionsPicker(amount: draft.amount ?? 0, friendName: selectedFriend.name, paidByMe: $draft.paidByMe, splitType: $draft.splitType, customOwedText: $draft.customOwedText, customFocus: focus, namesHomeCurrency: draft.isForeign)
                    }
                    .padding(.horizontal, DBMetrics.cardPadding)
                    .padding(.vertical, 6)
                    .background(Color.dbSurface, in: RoundedRectangle(cornerRadius: DBMetrics.cardRadius, style: .continuous))
                }
            }

            if draft.isPersonal || selectedFriend != nil {
                SectionLabel("Budget")
                    .padding(.top, 18)
                    .padding(.bottom, 8)
                budgetChips
                if let group = selectedGroup {
                    labelChips(for: group)
                        .padding(.top, 10)
                }
                if let caption = budgetCaption {
                    Text(caption)
                        .font(.footnote)
                        .foregroundStyle(Color.dbMuted)
                        .padding(.top, 6)
                }
            }

            if let selectedFriend, !draft.isPersonal, !SharedBudgetService.shared.budgets(for: selectedFriend).isEmpty {
                SectionLabel("Shared budget")
                    .padding(.top, 18)
                    .padding(.bottom, 8)
                sharedBudgetChips(for: selectedFriend)
                Text("Its full amount counts in the budget you share with \(selectedFriend.name).")
                    .font(.footnote)
                    .foregroundStyle(Color.dbMuted)
                    .padding(.top, 6)
            }

            dateAndNote
                .padding(.top, 18)

            if !warnings.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(warnings, id: \.self) { warning in
                        Label(warning, systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline)
                            .foregroundStyle(.orange)
                    }
                }
                .padding(.top, 16)
            }
        }
        .sheet(item: $addingLabelTo) { group in
            LabelEditorSheet(group: group) { label in
                draft.labelID = label.persistentModelID
            }
        }
        .onChange(of: draft.groupID) {
            // A label belongs to one budget.
            if let labelID = draft.labelID, !(selectedGroup?.sortedLabels.contains { $0.persistentModelID == labelID } ?? false) {
                draft.labelID = nil
            }
        }
        .sheet(isPresented: $showingGroupNew) {
            BudgetEditorSheet(target: .new(friend: nil), allowsSharing: false)
        }
        .onAppear {
            showsNote = draft.trimmedComment != nil
            followBudgetCurrency()
        }
        .onChange(of: budgetCurrency) {
            followBudgetCurrency()
        }
        .task(id: rateKey) {
            await fetchRate()
        }
    }

    /// The currency of the budget or shared budget picked, when it isn't the home one.
    private var budgetCurrency: BudgetCurrency? {
        if !draft.isPersonal, let budget = SharedBudgetService.shared.budget(id: draft.sharedBudgetID), let currency = budget.spendCurrency {
            return currency
        }
        return groups.first { $0.persistentModelID == draft.groupID }?.spendCurrency
    }

    /// A budget paid in another currency switches the amount to it, but only before you type a
    /// number (switching after would change what the number means) and until you pick one yourself.
    private func followBudgetCurrency() {
        guard !draft.currencyChosen, draft.typedAmount == nil else { return }
        draft.useCurrency(budgetCurrency?.code, fee: budgetCurrency?.feePercent)
    }

    /// The budget's currency, offered as a button when the amount is typed in another one.
    private var suggestedCurrency: BudgetCurrency? {
        guard let budgetCurrency, draft.currencyCode != budgetCurrency.code, !draft.currencyChosen else { return nil }
        return budgetCurrency
    }

    private func useBudgetCurrencyButton(_ currency: BudgetCurrency) -> some View {
        Button {
            pickCurrency(currency.code)
        } label: {
            Label("This budget is in \(currency.code). Use \(currency.code)", systemImage: "arrow.left.arrow.right")
                .font(.footnote.weight(.semibold))
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.tint)
        .accessibilityIdentifier("useBudgetCurrency")
    }

    /// The rate depends on the currency and the expense's day.
    private var rateKey: String {
        "\(draft.currencyCode ?? "")|\(ExchangeRateService.dayString(draft.date))"
    }

    private func fetchRate() async {
        guard let code = draft.currencyCode, !draft.rateEdited else { return }
        let service = ExchangeRateService.shared
        let home = AppCurrency.code
        if let cached = service.cachedQuote(from: code, to: home, on: draft.date) {
            draft.applyQuote(cached, for: code)
        }
        isFetchingRate = true
        defer { isFetchingRate = false }
        if let quote = await service.quote(from: code, to: home, on: draft.date) {
            draft.applyQuote(quote, for: code)
        }
    }

    // MARK: - Title and suggestions

    private var titleField: some View {
        TextField("What was it? e.g. Starbucks", text: $draft.title)
            .font(.body.weight(.semibold))
            .focused(focus, equals: .title)
            .submitLabel(.next)
            .onSubmit { focus.wrappedValue = .amount }
            .onChange(of: draft.title) {
                if draft.filledFrom != nil && draft.title != draft.filledFrom {
                    draft.filledFrom = nil
                }
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 48)
            .background(Color.dbSurface, in: RoundedRectangle(cornerRadius: DBMetrics.fieldRadius, style: .continuous))
            .accessibilityLabel("Title")
            .accessibilityIdentifier("expenseTitle")
    }

    private var suggestionList: some View {
        VStack(spacing: 0) {
            ForEach(matches) { suggestion in
                Button {
                    draft.apply(suggestion)
                    focus.wrappedValue = nil
                } label: {
                    SuggestionRow(suggestion: suggestion)
                }
                .buttonStyle(.plain)
                if suggestion.id != matches.last?.id {
                    Divider()
                }
            }
        }
        .background(Color.dbBackground, in: RoundedRectangle(cornerRadius: DBMetrics.fieldRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: DBMetrics.fieldRadius, style: .continuous).strokeBorder(Color.dbSeparator))
    }

    private var recentChips: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("Recent")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(suggestions.prefix(5)) { suggestion in
                        Button {
                            draft.apply(suggestion)
                        } label: {
                            HStack(spacing: 6) {
                                if let group = suggestion.group {
                                    GroupIcon(group: group, size: 26)
                                }
                                Text("\(suggestion.title) · \(suggestion.amount.formatted(.currency(code: AppCurrency.code)))")
                                    .font(.subheadline.weight(.semibold))
                            }
                            .padding(.leading, suggestion.group == nil ? 12 : 6)
                            .padding(.trailing, 12)
                            .frame(minHeight: 40)
                            .background(Color.dbSurface, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // MARK: - Amount

    private var currencyMenu: some View {
        let home = AppCurrency.code
        let current = draft.currencyCode ?? home
        return Menu {
            Button {
                pickCurrency(nil)
            } label: {
                Label("\(home) · \(AppCurrency.name(for: home))", systemImage: "house")
            }
            if let budget = budgetCurrency {
                Button {
                    pickCurrency(budget.code)
                } label: {
                    Label("\(budget.code) · \(AppCurrency.name(for: budget.code))", systemImage: "suitcase")
                }
            }
            Menu {
                ForEach(CurrencyConversion.allCodes.filter { $0 != home }, id: \.self) { code in
                    Button("\(code) · \(AppCurrency.name(for: code))") {
                        pickCurrency(code)
                    }
                }
            } label: {
                Label("Other currency", systemImage: "globe")
            }
        } label: {
            Label(current, systemImage: "chevron.up.chevron.down")
                .labelStyle(TrailingIconLabelStyle())
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 12)
                .frame(minHeight: 32)
                .foregroundStyle(draft.isForeign ? Color.dbAccent : Color.dbMuted)
                .background(draft.isForeign ? Color.dbAccent.opacity(0.12) : Color.dbSurface, in: Capsule())
        }
        .accessibilityLabel("Currency, \(AppCurrency.name(for: current))")
        .accessibilityIdentifier("expenseCurrency")
    }

    private func pickCurrency(_ code: String?) {
        draft.currencyChosen = true
        let fee = budgetCurrency?.code == code ? budgetCurrency?.feePercent : nil
        draft.useCurrency(code, fee: fee)
    }

    private func conversion(_ code: String) -> some View {
        let home = AppCurrency.code
        return VStack(spacing: 8) {
            Group {
                if let amount = draft.amount {
                    Text("≈ \(amount.formatted(.currency(code: home)))")
                        .dbNumberStyle()
                } else if draft.typedAmount != nil && draft.rate == nil {
                    Text(isFetchingRate ? "Getting today's rate…" : "Type the rate to see it in \(home)")
                        .foregroundStyle(Color.dbMuted)
                } else {
                    Text("Shown in \(home) once you type the amount")
                        .foregroundStyle(Color.dbMuted)
                }
            }
            .font(.headline)
            .frame(maxWidth: .infinity)

            VStack(spacing: 0) {
                conversionRow("1 \(code) in \(home)", text: rateBinding, placeholder: "Rate", field: .rate, identifier: "expenseRate")
                Divider()
                conversionRow("Card or cash fee %", text: $draft.feeText, placeholder: "0", field: .fee, identifier: "expenseFee")
                if let typed = draft.typedAmount, let rate = draft.rate, let fee = draft.feePercent, fee > 0 {
                    Divider()
                    LabeledContent("Fee") {
                        Text(CurrencyConversion.feeAmount(typed, rate: rate, feePercent: fee), format: .currency(code: home))
                            .dbNumberStyle()
                    }
                    .frame(minHeight: 44)
                }
            }
            .padding(.horizontal, DBMetrics.cardPadding)
            .background(Color.dbSurface, in: RoundedRectangle(cornerRadius: DBMetrics.cardRadius, style: .continuous))

            Text(rateHint(code))
                .font(.footnote)
                .foregroundStyle(draft.feePercent == nil ? Color.dbNegative : Color.dbMuted)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func conversionRow(_ title: String, text: Binding<String>, placeholder: String, field: Field, identifier: String) -> some View {
        LabeledContent(title) {
            TextField(placeholder, text: text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .focused(focus, equals: field)
                .frame(maxWidth: 120)
                .accessibilityIdentifier(identifier)
        }
        .frame(minHeight: 44)
    }

    /// Typing a rate keeps it: today's rate no longer replaces it.
    private var rateBinding: Binding<String> {
        Binding(
            get: { draft.rateText },
            set: {
                draft.rateText = $0
                draft.rateEdited = true
                draft.rateDay = nil
            }
        )
    }

    private func rateHint(_ code: String) -> String {
        if draft.feePercent == nil {
            return "The fee needs to be a percentage under 100."
        }
        if let day = draft.rateDay, let date = try? Date(day, strategy: .iso8601.year().month().day()) {
            return "Rate from \(date.formatted(.dateTime.day().month())). Saved in \(AppCurrency.code), with what you paid in \(code)."
        }
        if !CurrencyConversion.hasLiveRate(from: code, to: AppCurrency.code) && !draft.rateEdited {
            let missing = CurrencyConversion.liveCodes.contains(code) ? AppCurrency.code : code
            return "There's no live rate for \(missing). Type the rate from your bank or receipt."
        }
        return "Saved in \(AppCurrency.code), with what you paid in \(code)."
    }

    private var amountField: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(AppCurrency.symbol(for: draft.currencyCode ?? AppCurrency.code))
                .font(.system(size: min(symbolSize, 44), weight: .bold))
                .foregroundStyle(Color.dbMuted)
            TextField("0.00", text: $draft.amountText)
                .keyboardType(.decimalPad)
                .font(.system(size: min(amountSize, 76), weight: .black))
                .monospacedDigit()
                .tracking(-1.5)
                .fixedSize()
                .focused(focus, equals: .amount)
                .accessibilityLabel(draft.currencyCode.map { "Amount in \($0)" } ?? "Amount")
                .accessibilityIdentifier("expenseAmount")
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { focus.wrappedValue = .amount }
    }

    // MARK: - Who

    private var kindToggle: some View {
        HStack(spacing: 4) {
            kindButton("Just me", isOn: draft.isPersonal) {
                draft.isPersonal = true
            }
            kindButton("With a friend", isOn: !draft.isPersonal) {
                draft.isPersonal = false
            }
        }
        .padding(3)
        .background(Color.dbSurface, in: Capsule())
    }

    private func kindButton(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 40)
                .foregroundStyle(isOn ? Color.dbBackground : Color.dbMuted)
                .background(isOn ? Color.dbInk : .clear, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? [.isSelected] : [])
    }

    private var friendPicker: some View {
        Group {
            if friends.isEmpty {
                Text("Add a friend on the Friends tab first.")
                    .font(.subheadline)
                    .foregroundStyle(Color.dbMuted)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(friends) { friend in
                            let isOn = friend.persistentModelID == draft.friendID
                            Button {
                                draft.friendID = friend.persistentModelID
                            } label: {
                                VStack(spacing: 4) {
                                    FriendAvatar(name: friend.name, photoData: friend.displayPhoto, iconName: friend.iconName, size: 48)
                                        .overlay(
                                            RoundedRectangle.dbTile(size: 48)
                                                .strokeBorder(isOn ? Color.dbAccent : .clear, lineWidth: 2.5)
                                        )
                                    Text(friend.name)
                                        .font(.caption.weight(isOn ? .bold : .regular))
                                        .lineLimit(1)
                                        .frame(maxWidth: 64)
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(isOn ? [.isSelected] : [])
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    // MARK: - Budget

    private var selectedGroup: ExpenseGroup? {
        groups.first { $0.persistentModelID == draft.groupID }
    }

    /// The picked budget's labels, or one "+ Label" chip to start some. Always optional.
    private func labelChips(for group: ExpenseGroup) -> some View {
        let labels = group.sortedLabels
        return VStack(alignment: .leading, spacing: 8) {
            if !labels.isEmpty {
                Text("Label · optional")
                    .font(.dbSectionLabel)
                    .foregroundStyle(Color.dbMuted)
            }
            SelectedChipScroller(selectedID: draft.labelID.map(AnyHashable.init)) {
                ForEach(labels) { label in
                    let isOn = label.persistentModelID == draft.labelID
                    LabelChip(title: label.name, color: label.color, isOn: isOn) {
                        draft.labelID = isOn ? nil : label.persistentModelID
                    }
                    .id(AnyHashable(label.persistentModelID))
                }
                LabelChip(title: labels.isEmpty ? "Label" : "New", isAdd: true) {
                    addingLabelTo = group
                }
                .accessibilityIdentifier("addLabel")
            }
        }
    }

    private var budgetChips: some View {
        SelectedChipScroller(selectedID: draft.groupID.map(AnyHashable.init)) {
                ForEach(BudgetOrder.sorted(groups)) { group in
                    let isOn = group.persistentModelID == draft.groupID
                    Button {
                        draft.groupID = isOn ? nil : group.persistentModelID
                    } label: {
                        HStack(spacing: 6) {
                            GroupIcon(group: group, size: 26)
                            Text(group.name)
                                .font(.subheadline.weight(.semibold))
                        }
                        .padding(.leading, 6)
                        .padding(.trailing, 12)
                        .frame(minHeight: 40)
                        .foregroundStyle(isOn ? Color.dbBackground : Color.dbInk)
                        .background(isOn ? Color.dbInk : Color.dbSurface, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isOn ? [.isSelected] : [])
                    .id(AnyHashable(group.persistentModelID))
                }
                Button {
                    showingGroupNew = true
                } label: {
                    Label("New", systemImage: "plus")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 12)
                        .frame(minHeight: 40)
                        .background(Color.dbAccent.opacity(0.12), in: Capsule())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.tint)
        }
    }

    private func sharedBudgetChips(for friend: Friend) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(SharedBudgetService.shared.budgets(for: friend)) { budget in
                    let isOn = draft.sharedBudgetID == budget.id
                    Button {
                        draft.sharedBudgetID = isOn ? nil : budget.id
                    } label: {
                        Label(budget.name, systemImage: budget.displayIconName)
                            .font(.subheadline.weight(.semibold))
                            .labelStyle(.titleAndIcon)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 40)
                            .foregroundStyle(isOn ? Color.white : Color.dbInk)
                            .background(isOn ? Color.dbAccent : Color.dbSurface, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isOn ? [.isSelected] : [])
                }
            }
        }
        // A budget only belongs to the friend it's shared with.
        .onChange(of: draft.friendID) {
            if let id = draft.sharedBudgetID, !SharedBudgetService.shared.budgets(for: friend).contains(where: { $0.id == id }) {
                draft.sharedBudgetID = nil
            }
        }
    }

    private var budgetCaption: String? {
        guard !draft.isPersonal else { return nil }
        if draft.groupID == nil {
            return "Pick a budget to count your share in Expenses."
        }
        if draft.sharedShare == 0 {
            return "None of this is your spending, so it won't count in Expenses."
        }
        return "Your share of \(draft.sharedShare.formatted(.currency(code: AppCurrency.code))) counts in Expenses."
    }

    // MARK: - Date and note

    private var dateAndNote: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Side by side when they fit; at large text sizes the note button goes under the date.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    datePicker
                    noteButton
                }
                VStack(alignment: .leading, spacing: 8) {
                    datePicker
                    noteButton
                }
            }
            if showsNote {
                TextField("Note", text: $draft.comment, axis: .vertical)
                    .lineLimit(2...4)
                    .focused(focus, equals: .note)
                    .padding(12)
                    .background(Color.dbSurface, in: RoundedRectangle(cornerRadius: DBMetrics.fieldRadius, style: .continuous))
            }
        }
    }
}

private extension ExpenseForm {
    var datePicker: some View {
        DatePicker("Date", selection: $draft.date, displayedComponents: .date)
            .labelsHidden()
    }

    @ViewBuilder
    var noteButton: some View {
        if !showsNote {
            Button {
                showsNote = true
                focus.wrappedValue = .note
            } label: {
                Label("Add note", systemImage: "square.and.pencil")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 12)
                    .frame(minHeight: 36)
                    .background(Color.dbSurface, in: Capsule())
            }
            .buttonStyle(.plain)
        }
    }
}

/// Title, then the icon: for the currency chip's up-down chevron.
private struct TrailingIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.title
            configuration.icon
                .imageScale(.small)
        }
    }
}

private struct SuggestionRow: View {
    let suggestion: ExpenseSuggestion

    var body: some View {
        HStack(spacing: 10) {
            if let group = suggestion.group {
                GroupIcon(group: group, size: 30)
            } else {
                GroupIcon(name: suggestion.title, iconName: "clock.arrow.circlepath", color: .gray, size: 30)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(suggestion.title)
                    .font(.body.weight(.semibold))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(Color.dbMuted)
            }
            Spacer()
            Text(suggestion.amount, format: .currency(code: AppCurrency.code))
                .font(.dbAmount)
                .dbNumberStyle()
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 52)
        .contentShape(Rectangle())
    }

    private var detail: String {
        var parts: [String] = []
        if let group = suggestion.group {
            parts.append(group.name)
        }
        if let friend = suggestion.friend {
            parts.append("with \(friend.name)")
        }
        parts.append("\(suggestion.count) times")
        return parts.joined(separator: " · ")
    }
}
