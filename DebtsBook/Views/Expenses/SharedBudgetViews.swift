import SwiftUI
import SwiftData

/// Two-part bar: what you paid (accent) and what your friend paid (muted), out of the limit
/// (or of what was spent, without one).
struct SharedBudgetBar: View {
    let status: SharedBudgetStatus
    var height: CGFloat = 8
    var mine: Color = .dbAccent
    var theirs: Color = .dbMuted
    var track: Color = .dbSeparator

    var body: some View {
        GeometryReader { proxy in
            HStack(spacing: 0) {
                mine.frame(width: proxy.size.width * status.myFraction)
                theirs.frame(width: proxy.size.width * status.friendFraction)
                Spacer(minLength: 0)
            }
            .background(track)
            .clipShape(Capsule())
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// The budget's icon in its colour, like personal budgets.
struct SharedBudgetIcon: View {
    let budget: SharedBudget
    var size: CGFloat = 32

    var body: some View {
        GroupIcon(name: budget.name, iconName: budget.displayIconName, color: GroupStyle.color(named: budget.displayColorName) ?? .blue, size: size)
    }
}

/// A shared budget in a list: both avatars, name, what's left and the two-part bar.
struct SharedBudgetRow: View {
    let budget: SharedBudget
    let friend: Friend
    let status: SharedBudgetStatus
    var showsFriendName = true

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: DBMetrics.rowSpacing) {
                ZStack(alignment: .bottomTrailing) {
                    SharedBudgetIcon(budget: budget, size: 40)
                        .padding(.trailing, 6)
                        .padding(.bottom, 6)
                    FriendAvatar(name: friend.name, photoData: friend.displayPhoto, iconName: friend.iconName, size: 20)
                        .overlay(RoundedRectangle.dbTile(size: 20).strokeBorder(Color.dbSurface, lineWidth: 2))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(showsFriendName ? "\(budget.name) with \(friend.name)" : budget.name)
                        .font(.body.weight(.semibold))
                        .lineLimit(2)
                    Text(captionText)
                        .font(.caption)
                        .foregroundStyle(Color.dbMuted)
                }
                Spacer(minLength: 8)
                Text(leftText)
                    .font(.dbAmount)
                    .dbNumberStyle()
                    .foregroundStyle(status.isOver ? Color.dbNegative : Color.dbInk)
                    .fixedSize()
            }
            SharedBudgetBar(status: status)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private var captionText: String {
        let period = budget.period.rawValue.lowercased()
        guard let limit = status.limit else { return "No limit · this \(period)" }
        return "\(status.spent.formatted(.currency(code: AppCurrency.code))) spent of \(limit.formatted(.currency(code: AppCurrency.code))) this \(period)"
    }

    private var leftText: String {
        guard let left = status.left else {
            return "\(status.spent.formatted(.currency(code: AppCurrency.code))) spent"
        }
        let amount = abs(left).formatted(.currency(code: AppCurrency.code))
        return status.isOver ? "\(amount) over" : "\(amount) left"
    }
}

/// One shared budget: what's left, who paid what, and this period's expenses.
struct SharedBudgetDetailView: View {
    let budgetID: UUID
    @Query(sort: \Expense.date, order: .reverse) private var expenses: [Expense]
    @Query private var friends: [Friend]
    @State private var showingEdit = false
    @State private var showingAdd = false
    @State private var viewingExpense: Expense?
    @Environment(\.dismiss) private var dismiss
    private var service = SharedBudgetService.shared

    init(budgetID: UUID) {
        self.budgetID = budgetID
    }

    private var budget: SharedBudget? { service.budget(id: budgetID) }

    private var friend: Friend? {
        guard let budget else { return nil }
        return friends.first { $0.connectionID == budget.connectionID && $0.linkedUserID != nil }
    }

    var body: some View {
        Group {
            if let budget, let friend {
                content(budget: budget, friend: friend)
            } else {
                ContentUnavailableView("Shared budget removed", systemImage: "person.2.slash", description: Text("It was deleted, or you're no longer connected."))
            }
        }
        .dbScreenBackground()
        .navigationBarTitleDisplayMode(.large)
    }

    private func cardTitle(status: SharedBudgetStatus, period: BudgetPeriod) -> String {
        let period = period.rawValue.lowercased()
        if status.left == nil {
            return "Spent this \(period)"
        }
        if status.isOver {
            return "Over this \(period)"
        }
        return "Left this \(period)"
    }

    private func cardSubtitle(status: SharedBudgetStatus) -> String {
        guard let limit = status.limit else { return "No limit" }
        return "\(status.spent.formatted(.currency(code: AppCurrency.code))) spent of \(limit.formatted(.currency(code: AppCurrency.code)))"
    }

    private func content(budget: SharedBudget, friend: Friend) -> some View {
        let status = budget.status(in: expenses)
        let tagged = budget.expenses(in: expenses)
        return List {
            Section {
                HStack(spacing: DBMetrics.rowSpacing) {
                    SharedBudgetIcon(budget: budget, size: 40)
                    Text("With \(friend.name)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.dbMuted)
                }
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 12, trailing: 0))
                .listRowBackground(Color.clear)

                VStack(alignment: .leading, spacing: 8) {
                    Text(cardTitle(status: status, period: budget.period))
                        .font(.subheadline)
                        .opacity(0.85)
                    Text(abs(status.left ?? status.spent), format: .currency(code: AppCurrency.code))
                        .font(.dbHeroNumber)
                        .dbNumberStyle()
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Text(cardSubtitle(status: status))
                        .font(.subheadline)
                        .opacity(0.85)
                    SharedBudgetBar(status: status, height: 10, mine: .white, theirs: .white.opacity(0.5), track: .white.opacity(0.2))
                        .padding(.top, 4)
                    HStack(spacing: 16) {
                        Label("You paid \(status.paidByMe.formatted(.currency(code: AppCurrency.code)))", systemImage: "square.fill")
                        Label("\(friend.name) paid \(status.paidByFriend.formatted(.currency(code: AppCurrency.code)))", systemImage: "square.fill")
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white.opacity(0.6), .white)
                    }
                    .font(.footnote.weight(.semibold))
                    .labelStyle(.titleAndIcon)
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(DBMetrics.cardPadding)
                .background(Color.dbBrand, in: RoundedRectangle(cornerRadius: DBMetrics.cardRadius, style: .continuous))
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)

                Button {
                    showingAdd = true
                } label: {
                    Label("Add expense", systemImage: "plus")
                        .frame(maxWidth: .infinity, minHeight: 36)
                }
                .dbSecondaryButton()
                .controlSize(.large)
                .listRowInsets(EdgeInsets(top: 12, leading: 0, bottom: 0, trailing: 0))
                .listRowBackground(Color.clear)
            } footer: {
                Text("Shared with \(friend.name). You can both add to it and change it.")
            }

            Section {
                if tagged.isEmpty {
                    Text("Nothing yet this \(budget.period.rawValue.lowercased()). Add an expense with \(friend.name) and pick this budget.")
                        .font(.subheadline)
                        .foregroundStyle(Color.dbMuted)
                } else {
                    ForEach(tagged) { expense in
                        Button {
                            viewingExpense = expense
                        } label: {
                            ExpenseRow(expense: expense)
                                .contentShape(Rectangle())
                        }
                        .tint(.primary)
                    }
                }
            } header: {
                SectionLabel("This \(budget.period.rawValue.lowercased())")
            } footer: {
                Text("Shared budget expenses don't change what you and \(friend.name) owe each other.")
            }
            .dbCardRow()
        }
        .navigationTitle(budget.name)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Edit", systemImage: "pencil") {
                    showingEdit = true
                }
                .labelStyle(.titleAndIcon)
            }
        }
        .sheet(isPresented: $showingEdit) {
            SharedBudgetEditSheet(budget: budget, friend: friend) { deleted in
                if deleted { dismiss() }
            }
        }
        .sheet(isPresented: $showingAdd) {
            ExpenseNewView(friend: friend, sharedBudget: budget)
        }
        .sheet(item: $viewingExpense) { expense in
            ExpenseDetailView(expense: expense)
        }
    }
}

/// Create a budget shared with a connected friend, or edit / delete one.
struct SharedBudgetEditSheet: View {
    let budget: SharedBudget?
    /// Pre-picked friend (from their page or an existing budget); nil lets you choose.
    let friend: Friend?
    var onFinish: (_ deleted: Bool) -> Void = { _ in }

    @Query(sort: \Friend.name) private var friends: [Friend]
    @Query private var expenses: [Expense]
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @State private var name = ""
    @State private var limitText = ""
    @State private var period: BudgetPeriod = .month
    @State private var colorName: String?
    @State private var iconName: String? = GroupStyle.fallbackIconName
    /// Once the user picks an icon themselves, stop replacing it as they type the name.
    @State private var iconChosenManually = false
    @State private var friendID: PersistentIdentifier?
    @State private var isSaving = false
    @State private var showingDeleteConfirmation = false
    @State private var didDelete = false
    private var service = SharedBudgetService.shared

    init(budget: SharedBudget? = nil, friend: Friend? = nil, onFinish: @escaping (_ deleted: Bool) -> Void = { _ in }) {
        self.budget = budget
        self.friend = friend
        self.onFinish = onFinish
    }

    private var connectedFriends: [Friend] {
        friends.filter { $0.linkedUserID != nil && $0.connectionID != nil }
    }

    private var pickedFriend: Friend? {
        friend ?? connectedFriends.first { $0.persistentModelID == friendID }
    }

    /// Empty means no limit.
    private var limit: Decimal? {
        guard let value = ExpenseDraft.parse(limitText), value > 0 else { return nil }
        return value
    }

    private var limitIsValid: Bool {
        limitText.trimmingCharacters(in: .whitespaces).isEmpty || limit != nil
    }

    private var isValid: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty && limitIsValid && pickedFriend != nil
    }

    var body: some View {
        NavigationStack {
            Form {
                GroupStylePreview(name: name, colorName: colorName, iconName: iconName)
                    .dbCardRow()

                Section {
                    TextField("Name, e.g. Groceries", text: $name)
                        .textInputAutocapitalization(.words)
                    LabeledContent("Limit") {
                        TextField("No limit", text: $limitText)
                            .dbAmountField()
                    }
                    Picker("Period", selection: $period) {
                        ForEach(BudgetPeriod.allCases, id: \.self) { period in
                            Text(period.rawValue).tag(period)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                .dbCardRow()

                Section {
                    if let friend {
                        LabeledContent("With") {
                            HStack(spacing: 8) {
                                FriendAvatar(name: friend.name, photoData: friend.displayPhoto, iconName: friend.iconName, size: 28)
                                Text(friend.name)
                            }
                        }
                    } else if connectedFriends.isEmpty {
                        Text("Connect with a friend first. Shared budgets are for friends who also use DebtsBook.")
                            .foregroundStyle(Color.dbMuted)
                    } else {
                        Picker("With", selection: $friendID) {
                            Text("Choose a friend").tag(PersistentIdentifier?.none)
                            ForEach(connectedFriends) { friend in
                                Text(friend.name).tag(Optional(friend.persistentModelID))
                            }
                        }
                    }
                } footer: {
                    if let error = service.lastError {
                        Text(error).foregroundStyle(Color.dbNegative)
                    } else {
                        Text("\(pickedFriend?.name ?? "Your friend") sees this budget straight away and can add to it or change it. Each change shows in Activity.")
                    }
                }
                .dbCardRow()

                GroupStyleSections(name: name, colorName: $colorName, iconName: iconBinding)

                if budget != nil {
                    Section {
                        Button(role: .destructive) {
                            showingDeleteConfirmation = true
                        } label: {
                            DestructiveLabel("Delete Shared Budget", systemImage: "trash")
                        }
                    } footer: {
                        Text("Deletes it for both of you. The expenses stay.")
                    }
                    .dbCardRow()
                }
            }
            .dbScreenBackground()
            .navigationTitle(budget == nil ? "New Shared Budget" : "Edit Shared Budget")
            .navigationBarTitleDisplayMode(.inline)
            .keyboardDoneButton()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    Task { await save() }
                } label: {
                    Group {
                        if isSaving {
                            ProgressView()
                        } else if budget == nil {
                            Label("Create and Share", systemImage: "person.2.fill")
                        } else {
                            Label("Save changes", systemImage: "checkmark")
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!isValid || isSaving)
                .padding()
            }
            .confirmationModal(
                isPresented: $showingDeleteConfirmation,
                title: "Delete this shared budget?",
                message: "It's removed for both of you. Its expenses stay as normal shared expenses.",
                confirmLabel: "Delete",
                successMessage: "Shared budget deleted",
                onConfirm: { await deleteBudget() },
                onDismiss: {
                    if didDelete {
                        onFinish(true)
                        dismiss()
                    }
                }
            )
        }
        .presentationBackground(Color.dbBackground)
        .onAppear {
            service.lastError = nil
            if let budget {
                name = budget.name
                limitText = budget.limit.map(ExpenseDraft.text(for:)) ?? ""
                period = budget.period
                colorName = budget.displayColorName
                iconName = budget.displayIconName
                iconChosenManually = budget.iconName != nil
            } else {
                let used = Set(service.budgets.compactMap(\.colorName))
                colorName = GroupStyle.colorNames.first { !used.contains($0) } ?? GroupStyle.colorNames[service.budgets.count % GroupStyle.colorNames.count]
            }
        }
        .onChange(of: name) {
            if !iconChosenManually {
                iconName = GroupStyle.defaultIconName(for: name)
            }
        }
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
        guard isValid, let friend = pickedFriend else { return }
        isSaving = true
        defer { isSaving = false }
        if let budget {
            guard await service.update(budget, name: name, limit: limit, period: period, iconName: iconName, colorName: colorName) else { return }
        } else {
            guard await service.create(name: name, limit: limit, period: period, iconName: iconName, colorName: colorName, with: friend) != nil else { return }
        }
        onFinish(false)
        dismiss()
    }

    private func deleteBudget() async -> Bool {
        guard let budget, await service.delete(budget) else { return false }
        // The server clears the tag on its expenses; mirror it now instead of waiting for a pull.
        for expense in expenses where expense.sharedBudgetID == budget.id {
            expense.sharedBudgetID = nil
        }
        DataStore.commit(modelContext)
        didDelete = true
        return true
    }
}
