import SwiftUI
import SwiftData

/// Pending card payments and shared expenses waiting for a group, shown at the top of Expenses.
struct ExpenseInboxSections: View {
    /// Owned by the screen: a sheet attached inside List rows doesn't present reliably.
    @Binding var loggingPending: PendingExpense?
    /// Asks the screen to confirm a refund, for the same reason.
    let onRefund: (RefundRequest) -> Void
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Expense.date, order: .reverse) private var expenses: [Expense]
    @Query(sort: \PendingExpense.date, order: .reverse) private var pendingExpenses: [PendingExpense]
    @Query(sort: \ExpenseGroup.name) private var groups: [ExpenseGroup]
    @Query(sort: \Friend.name) private var friends: [Friend]
    @AppStorage(ApplePayCaptureStatus.firstCaptureSeenKey) private var firstCaptureSeen = false
    /// Bumped after an auto-log answer so the offer, kept in UserDefaults, redraws.
    @State private var rulesVersion = 0

    /// The first payment the automation delivered: say the setup works, once.
    private var showsFirstCaptureNote: Bool {
        !firstCaptureSeen && ApplePayCaptureStatus.load().lastDate != nil
    }

    private var toCategorize: [Expense] {
        expenses.filter(\.needsCategorizing)
    }

    var body: some View {
        Group {
            if !pendingExpenses.isEmpty {
                Section {
                    if showsFirstCaptureNote {
                        FirstCaptureNote {
                            firstCaptureSeen = true
                        }
                    }
                    let usuals = usualChoices()
                    if suggestedCount(usuals) >= 2 {
                        Button("Log \(suggestedCount(usuals)) as usual", systemImage: "checkmark.circle") {
                            logAllSuggested(usuals)
                        }
                        .accessibilityIdentifier("logAllSuggested")
                        .dbCardRow()
                    }
                    if let offer = autoLogOffer(usuals) {
                        AutoLogOfferRow(merchant: offer.pending.merchant, budget: offer.usual.group?.name ?? "", count: offer.usual.count) {
                            AutoLogRules.trust(offer.pending.merchant)
                            AutoLog.run(in: modelContext)
                            rulesVersion += 1
                        } onDecline: {
                            AutoLogRules.decline(offer.pending.merchant)
                            rulesVersion += 1
                        }
                        .dbCardRow()
                    }
                    ForEach(pendingExpenses) { pending in
                        pendingRow(pending, usual: usuals[pending.persistentModelID])
                            .tint(.primary)
                            .accessibilityIdentifier("pendingExpenseRow")
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    DataStore.delete(pending, from: modelContext)
                                } label: {
                                    Label("Dismiss", systemImage: "xmark")
                                }
                            }
                            .swipeActions(edge: .leading) {
                                Button {
                                    loggingPending = pending
                                } label: {
                                    Label("Log", systemImage: "square.and.pencil")
                                }
                                .tint(Color.dbAccent)
                            }
                    }
                    .dbCardRow()
                } header: {
                    SectionLabel("Pending · \(pendingExpenses.count)")
                } footer: {
                    Text("Tap to log it, or swipe to dismiss.")
                }
            }

            let autoLogged = AutoLog.recent(expenses)
            if !autoLogged.isEmpty {
                Section {
                    ForEach(autoLogged) { expense in
                        HStack(spacing: DBMetrics.rowSpacing) {
                            ExpenseRow(expense: expense, showsDate: false)
                            Button("Undo", systemImage: "arrow.uturn.backward") {
                                AutoLog.undo(expense, in: modelContext)
                            }
                            .dbSecondaryButton()
                            .accessibilityIdentifier("undoAutoLog")
                        }
                    }
                    .dbCardRow()
                } header: {
                    SectionLabel("Logged automatically · \(autoLogged.count)")
                } footer: {
                    Text("Logged the way you usually log these shops. Undo puts one back in Pending. Manage shops in Settings › Apple Pay Import.")
                }
            }

            if !toCategorize.isEmpty {
                Section {
                    ForEach(toCategorize) { expense in
                        Menu {
                            ExpenseGroupChoices(expense: expense, groups: groups)
                        } label: {
                            ToCategorizeRow(expense: expense)
                        }
                        .tint(.primary)
                        .accessibilityIdentifier("toCategorizeRow")
                        .swipeActions(edge: .trailing) {
                            Button {
                                assignGroup(nil, to: expense, in: modelContext)
                            } label: {
                                Label("Skip", systemImage: "xmark")
                            }
                            .tint(.gray)
                        }
                    }
                    .dbCardRow()
                } header: {
                    SectionLabel("To categorize · \(toCategorize.count)")
                } footer: {
                    Text("Tap to pick a budget so your share counts in Expenses, or swipe to skip.")
                }
            }
        }
    }

    // MARK: - One-tap logging

    /// How each pending payment's merchant is usually logged, read once per redraw.
    private func usualChoices() -> [PersistentIdentifier: ExpenseSuggestion] {
        var result: [PersistentIdentifier: ExpenseSuggestion] = [:]
        for pending in pendingExpenses {
            result[pending.persistentModelID] = ExpenseSuggestions.usual(for: pending.merchant, in: expenses)
        }
        return result
    }

    /// The first pending payment whose shop could be logged automatically from now on.
    private func autoLogOffer(_ usuals: [PersistentIdentifier: ExpenseSuggestion]) -> (pending: PendingExpense, usual: ExpenseSuggestion)? {
        _ = rulesVersion
        for pending in pendingExpenses {
            if let usual = usuals[pending.persistentModelID], AutoLogRules.shouldOffer(merchant: pending.merchant, usual: usual),
               quickDraft(pending, usual: usual) != nil {
                return (pending, usual)
            }
        }
        return nil
    }

    /// The expense one tap would save; nil when it needs the full form (a foreign payment with
    /// no saved rate, or a friend who's gone).
    private func quickDraft(_ pending: PendingExpense, usual: ExpenseSuggestion?, budget: BudgetChoice = .usual) -> ExpenseDraft? {
        let draft = ExpenseDraft(pending: pending, usual: budget == .usual ? usual : nil)
        if let usual {
            draft.useUsualName(usual)
        }
        switch budget {
        case .usual, .none:
            break
        case .group(let id):
            draft.groupID = id
        case .split(let friendID):
            draft.splitEqually(with: friendID, budget: usual?.group?.persistentModelID, label: usual?.label?.persistentModelID)
        }
        return draft.isValid ? draft : nil
    }

    /// Friends you share expenses with, most expenses first: the "Split with" choices.
    private var frequentFriends: [Friend] {
        guard Self.sharesWithFriends else { return [] }
        let counts = Dictionary(grouping: expenses.compactMap(\.friend), by: \.persistentModelID).mapValues(\.count)
        return Array(friends.sorted { (counts[$0.persistentModelID] ?? 0) > (counts[$1.persistentModelID] ?? 0) }.prefix(5))
    }

    /// Friends need an account. UI tests run signed out, so -friendsInUITests lets them see the
    /// split choices (their seeded friend isn't linked, so nothing syncs).
    static var sharesWithFriends: Bool {
        AuthService.shared.isSignedIn
            || (TestModelContainer.isUITesting && ProcessInfo.processInfo.arguments.contains("-friendsInUITests"))
    }

    /// Payments whose usual choice includes a budget: the ones "Log all" files.
    private func suggestedCount(_ usuals: [PersistentIdentifier: ExpenseSuggestion]) -> Int {
        pendingExpenses.filter { pending in
            guard let usual = usuals[pending.persistentModelID], usual.group != nil else { return false }
            return quickDraft(pending, usual: usual) != nil
        }.count
    }

    private func logAllSuggested(_ usuals: [PersistentIdentifier: ExpenseSuggestion]) {
        for pending in pendingExpenses {
            guard let usual = usuals[pending.persistentModelID], usual.group != nil,
                  let draft = quickDraft(pending, usual: usual) else { continue }
            saveNewExpense(from: draft, friends: friends, groups: groups, replacing: pending, in: modelContext)
        }
    }

    private func log(_ pending: PendingExpense, usual: ExpenseSuggestion?, budget: BudgetChoice) {
        guard let draft = quickDraft(pending, usual: usual, budget: budget) else {
            loggingPending = pending
            return
        }
        saveNewExpense(from: draft, friends: friends, groups: groups, replacing: pending, in: modelContext)
    }

    /// A menu of one-tap choices when there's something to choose; otherwise tapping opens the form.
    @ViewBuilder
    private func pendingRow(_ pending: PendingExpense, usual: ExpenseSuggestion?) -> some View {
        let canQuickLog = quickDraft(pending, usual: nil, budget: .none) != nil
        let splitFriends = frequentFriends
        let refunded = ExpenseRefund.match(for: pending, in: expenses)
        if refunded != nil || (canQuickLog && (usual != nil || !groups.isEmpty || !splitFriends.isEmpty)) {
            Menu {
                if let usual, quickDraft(pending, usual: usual) != nil {
                    Button(Self.usualTitle(usual), systemImage: "checkmark.circle") {
                        log(pending, usual: usual, budget: .usual)
                    }
                }
                if canQuickLog && !splitFriends.isEmpty {
                    Section("Split equally, I paid") {
                        ForEach(splitFriends) { friend in
                            Button("Split with \(friend.name)", systemImage: "person.2") {
                                log(pending, usual: usual, budget: .split(friend.persistentModelID))
                            }
                        }
                    }
                }
                if canQuickLog {
                    Section("Just me") {
                        ForEach(groups) { group in
                            Button(group.name) {
                                log(pending, usual: usual, budget: .group(group.persistentModelID))
                            }
                        }
                        Button("No budget") {
                            log(pending, usual: usual, budget: .none)
                        }
                    }
                }
                if let refunded {
                    Button("It was a refund…", systemImage: "arrow.uturn.backward") {
                        onRefund(RefundRequest(pending: pending, expense: refunded))
                    }
                }
                Button("Edit details…", systemImage: "square.and.pencil") {
                    loggingPending = pending
                }
            } label: {
                PendingExpenseRow(pending: pending)
            }
        } else {
            Button {
                loggingPending = pending
            } label: {
                PendingExpenseRow(pending: pending)
            }
        }
    }

    static func usualTitle(_ usual: ExpenseSuggestion) -> String {
        var place = usual.group?.name ?? ""
        if let label = usual.label {
            place += " › \(label.name)"
        }
        if let friend = usual.friend, AuthService.shared.isSignedIn {
            return place.isEmpty ? "Log with \(friend.name)" : "Log to \(place) with \(friend.name)"
        }
        return place.isEmpty ? "Log as usual" : "Log to \(place)"
    }
}

/// Where a one-tap log goes: how you usually log the merchant, a budget just for you, or no budget.
private enum BudgetChoice: Equatable {
    case usual
    case group(PersistentIdentifier)
    case none
    /// Split equally with this friend, paid by me, in the merchant's usual budget.
    case split(PersistentIdentifier)
}

/// Shown above the first captured payment until the person closes it.
private struct FirstCaptureNote: View {
    let onClose: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "checkmark.circle.fill")
                .font(.title3)
                .foregroundStyle(Color.dbPositive)
            VStack(alignment: .leading, spacing: 4) {
                Text("Apple Pay Import works!")
                    .font(.subheadline.weight(.semibold))
                Text("Each Apple Pay payment you make will show up here, ready to log.")
                    .font(.caption)
                    .foregroundStyle(Color.dbMuted)
            }
            Spacer(minLength: 0)
            Button("Got it", systemImage: "xmark", action: onClose)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .foregroundStyle(Color.dbMuted)
                .accessibilityIdentifier("firstCaptureNoteClose")
        }
    }
}

private struct ToCategorizeRow: View {
    let expense: Expense

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "folder.badge.questionmark")
                .font(.subheadline)
                .foregroundStyle(Color.dbAccent)
                .frame(width: 36, height: 36)
                .background(Color.dbAccent.opacity(0.15), in: RoundedRectangle.dbTile(size: 36))
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(expense.title)
                    Spacer()
                    Text(expense.myShare, format: .currency(code: AppCurrency.code))
                        .dbNumberStyle()
                }
                HStack {
                    Text(expense.paidByLabel)
                    Text(expense.date, format: .dateTime.day().month().year())
                    Spacer()
                    Text("Your share")
                }
                .font(.caption)
                .foregroundStyle(Color.dbMuted)
            }
        }
        .contentShape(Rectangle())
    }
}

private struct PendingExpenseRow: View {
    let pending: PendingExpense

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "creditcard.fill")
                .font(.subheadline)
                .foregroundStyle(.orange)
                .frame(width: 36, height: 36)
                .background(.orange.opacity(0.15), in: RoundedRectangle.dbTile(size: 36))
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(pending.merchant)
                    Spacer()
                    Text(pending.amount, format: .currency(code: pending.displayCurrencyCode))
                        .dbNumberStyle()
                }
                HStack {
                    Text(subtitle)
                        .foregroundStyle(Color.dbMuted)
                    Spacer()
                    Text("Pending")
                        .foregroundColor(.orange)
                }
                .font(.caption)
            }
        }
    }

    private var subtitle: String {
        let date = pending.date.formatted(date: .abbreviated, time: .shortened)
        guard let card = pending.cardName, !card.isEmpty else { return date }
        return "\(card) · \(date)"
    }
}

/// "Always log Countdown to Groceries automatically?" once a shop is always logged the same way.
private struct AutoLogOfferRow: View {
    let merchant: String
    let budget: String
    let count: Int
    let onAccept: () -> Void
    let onDecline: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Always log \(merchant) to \(budget) automatically?", systemImage: "bolt.fill")
                .font(.subheadline.weight(.semibold))
            Text("You've logged it there \(count) times. Each one shows here for a few days with Undo, and you can stop anytime in Settings.")
                .font(.footnote)
                .foregroundStyle(Color.dbMuted)
            HStack {
                Button("Always", systemImage: "bolt.fill", action: onAccept)
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("autoLogAlways")
                Button("Not now", systemImage: "xmark", action: onDecline)
                    .dbSecondaryButton()
                    .accessibilityIdentifier("autoLogNotNow")
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("autoLogOffer")
    }
}
