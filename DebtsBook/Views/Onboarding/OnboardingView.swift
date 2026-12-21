import SwiftUI
import SwiftData
import PhotosUI

/// The welcome setup: profile (sign in or offline), budgets (optional), Apple Pay Import
/// (optional) and, signed in, friends (optional). Opens on first launch and again from
/// Settings › Setup guide; running it again only adds, it never removes what's already set up.
struct OnboardingView: View {
    private enum Step: Hashable {
        case welcome, profile, budgets, applePay, friends, done
    }

    private enum Mode {
        case online, offline
    }

    private static let suggestions = ["Groceries", "Eating out", "Transport", "Home", "Fun", "Health", "Subscriptions"]

    /// Opened from Settings: it can be closed, and starts from what's already set up.
    let isRerun: Bool

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @AppStorage(OnboardingProgress.completedKey) private var completed = false
    @Query(sort: \ExpenseGroup.name) private var groups: [ExpenseGroup]
    @Query private var budgets: [Budget]
    @Query(sort: \Friend.name) private var friends: [Friend]
    @State private var authService = AuthService.shared
    @State private var requests = FriendRequestService.shared
    private var profile = ProfileService.shared
    private var sharedBudgets = SharedBudgetService.shared

    @State private var step: Step = .welcome
    @State private var mode: Mode?
    @State private var showingSignIn = false

    @State private var name = ""
    @State private var username = ""
    @State private var discoverable = true
    @State private var photoItem: PhotosPickerItem?
    @State private var showingPhotoPicker = false
    @State private var isSavingPhoto = false
    @State private var isSaving = false
    @State private var profileError: String?

    @State private var picked: [String] = []
    @State private var amounts: [String: String] = [:]
    @State private var period: BudgetPeriod = .month
    @State private var customName = ""
    @State private var createdBudgets = 0

    @State private var applePayStatus = ApplePayCaptureStatus.load()
    @State private var showingApplePaySetup = false
    /// The setup steps were opened in this run, so the step offers Continue instead of Set Up.
    @State private var openedApplePaySetup = false

    @State private var showingFriendNew = false
    @State private var showingRedeem = false
    @State private var showingSharedBudget = false

    init(isRerun: Bool = false) {
        self.isRerun = isRerun
    }

    private var isSignedIn: Bool { authService.isSignedIn }

    private var steps: [Step] {
        if isSignedIn || mode == .online {
            return [.profile, .budgets, .applePay, .friends]
        }
        if mode == .offline {
            return [.profile, .budgets, .applePay]
        }
        return [.profile, .budgets, .applePay, .friends]
    }

    private var stepIndex: Int { steps.firstIndex(of: step) ?? 0 }

    private var normalizedUsername: String { FriendRequestService.normalizedUsername(username) }

    private var usernameIsValid: Bool { (3...20).contains(normalizedUsername.count) }

    var body: some View {
        NavigationStack {
            Group {
                switch step {
                case .welcome:
                    welcome
                case .done:
                    done
                default:
                    stepScreen
                }
            }
            .background(Color.dbBackground)
            .toolbar(.hidden, for: .navigationBar)
            .keyboardDoneButton()
        }
        .animation(.easeInOut(duration: 0.25), value: step)
        .sheet(isPresented: $showingSignIn) {
            SignInRequiredView()
        }
        .sheet(isPresented: $showingApplePaySetup, onDismiss: { applePayStatus = .load() }) {
            NavigationStack {
                ApplePayImportView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done", systemImage: "checkmark") {
                                showingApplePaySetup = false
                            }
                            .accessibilityIdentifier("onboarding.applePayDone")
                        }
                    }
            }
        }
        .sheet(isPresented: $showingFriendNew) {
            FriendNewView()
        }
        .sheet(isPresented: $showingRedeem) {
            RedeemInviteView()
        }
        .sheet(isPresented: $showingSharedBudget) {
            BudgetEditorSheet(target: .new(friend: nil), prefersShared: true)
        }
        .photosPicker(isPresented: $showingPhotoPicker, selection: $photoItem, matching: .images)
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task {
                isSavingPhoto = true
                if let data = try? await item.loadTransferable(type: Data.self) {
                    _ = await profile.setPhoto(data)
                }
                isSavingPhoto = false
                photoItem = nil
            }
        }
        .onAppear(perform: load)
        .onChange(of: authService.isSignedIn) { _, signedIn in
            if signedIn {
                mode = .online
                Task {
                    await requests.refresh()
                    await profile.refresh()
                    load()
                }
            }
        }
    }

    // MARK: Welcome

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 24) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if isRerun {
                        closeButton
                    }
                    IconTile(systemName: "wallet.bifold.fill")
                        .padding(.top, isRerun ? 0 : 40)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Welcome to DebtsBook")
                            .font(.largeTitle.weight(.heavy))
                        Text(isRerun
                             ? "Go through the steps again. Nothing you already set up is lost."
                             : "A few quick steps and you're ready. You can come back to this any time from Settings.")
                            .font(.body)
                            .foregroundStyle(Color.dbMuted)
                    }
                    VStack(spacing: 0) {
                        welcomeRow(number: 1, title: "Your profile", detail: "Sign in, or use it offline on this iPhone", optional: false)
                        Divider()
                        welcomeRow(number: 2, title: "Budgets", detail: "What you spend on, with or without limits", optional: true)
                        Divider()
                        welcomeRow(number: 3, title: "Apple Pay", detail: "Log your payments automatically", optional: true)
                        Divider()
                        welcomeRow(number: 4, title: "Friends", detail: "Connect and share budgets. Needs sign in", optional: true)
                    }
                    .padding(.horizontal, DBMetrics.cardPadding)
                    .background(Color.dbSurface, in: RoundedRectangle(cornerRadius: DBMetrics.cardRadius, style: .continuous))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            Button {
                step = .profile
            } label: {
                Label("Get Started", systemImage: "arrow.right")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .accessibilityIdentifier("onboarding.start")
        }
        .padding(24)
    }

    private func welcomeRow(number: Int, title: String, detail: String, optional: Bool) -> some View {
        HStack(spacing: DBMetrics.rowSpacing) {
            Text("\(number)")
                .font(.headline.weight(.heavy))
                .foregroundStyle(.tint)
                .frame(width: 36, height: 36)
                .background(Color.dbBrandTint, in: RoundedRectangle.dbTile(size: 36))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body.weight(.semibold))
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(Color.dbMuted)
            }
            Spacer(minLength: 8)
            if optional {
                Text("Optional")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.dbMuted)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.dbSeparator.opacity(0.6), in: Capsule())
            }
        }
        .padding(.vertical, 12)
    }

    private var closeButton: some View {
        Button("Close", systemImage: "xmark") {
            dismiss()
        }
        .labelStyle(.titleAndIcon)
        .dbSecondaryButton()
        .accessibilityIdentifier("onboarding.close")
    }

    // MARK: Steps

    private var stepScreen: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                Group {
                    switch step {
                    case .profile: profileStep
                    case .budgets: budgetsStep
                    case .applePay: applePayStep
                    default: friendsStep
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
            .scrollDismissesKeyboard(.interactively)
            bottomBar
        }
    }

    private var header: some View {
        VStack(spacing: 14) {
            HStack {
                Button {
                    goBack()
                } label: {
                    Label("Back", systemImage: "chevron.left")
                }
                .labelStyle(.titleAndIcon)
                .dbSecondaryButton()
                Spacer()
                Text("Step \(stepIndex + 1) of \(steps.count)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.dbMuted)
                Spacer()
                if step == .budgets || step == .friends {
                    Button("Skip", systemImage: "forward") {
                        advance()
                    }
                    .labelStyle(.titleAndIcon)
                    .dbSecondaryButton()
                    .accessibilityIdentifier("onboarding.skip")
                } else {
                    Color.clear.frame(width: 80, height: 1)
                }
            }
            HStack(spacing: 6) {
                ForEach(steps.indices, id: \.self) { index in
                    Capsule()
                        .fill(index <= stepIndex ? Color.dbAccent : Color.dbSeparator)
                        .frame(height: 5)
                }
            }
            .accessibilityHidden(true)
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    private var bottomBar: some View {
        VStack(spacing: 8) {
            if let profileError, step == .profile {
                Text(profileError)
                    .font(.footnote)
                    .foregroundStyle(Color.dbNegative)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Button {
                Task { await next() }
            } label: {
                Group {
                    if isSaving {
                        ProgressView()
                    } else {
                        Label(nextLabel, systemImage: nextIcon)
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(!canContinue || isSaving)
            .accessibilityIdentifier("onboarding.next")
            if step == .applePay && offersApplePaySetup {
                Button {
                    advance()
                } label: {
                    Label("Maybe Later", systemImage: "clock")
                        .frame(maxWidth: .infinity)
                }
                .dbSecondaryButton()
                .controlSize(.large)
                .accessibilityIdentifier("onboarding.applePayLater")
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background(Color.dbBackground)
    }

    private func title(_ text: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(text)
                .font(.title.weight(.heavy))
            Text(detail)
                .font(.subheadline)
                .foregroundStyle(Color.dbMuted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var nextLabel: String {
        switch step {
        case .budgets:
            if picked.isEmpty {
                return "Continue"
            }
            return picked.count == 1 ? "Create 1 Budget" : "Create \(picked.count) Budgets"
        case .applePay:
            if offersApplePaySetup {
                return "Set Up"
            }
            return step == steps.last ? "Finish Setup" : "Continue"
        case .friends:
            return "Finish Setup"
        default:
            return "Continue"
        }
    }

    private var nextIcon: String {
        if step == .applePay && offersApplePaySetup {
            return "wave.3.right"
        }
        return step == steps.last ? "checkmark" : "arrow.right"
    }

    private var canContinue: Bool {
        guard step == .profile else { return true }
        if isSignedIn {
            return usernameIsValid
        }
        return mode == .offline
    }

    // MARK: Profile

    private var profileStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            title("Your profile", isSignedIn ? "This is how friends see you." : "How do you want to use DebtsBook?")

            if !isSignedIn {
                HStack(spacing: 10) {
                    modeCard(.online, title: "Sign in", detail: "Back up, sync and split with friends", systemImage: "icloud")
                    modeCard(.offline, title: "Use offline", detail: "Only on this iPhone, no account", systemImage: "iphone")
                }
            }

            if mode == .online && !isSignedIn {
                Button {
                    showingSignIn = true
                } label: {
                    Label("Sign In", systemImage: "person.crop.circle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                Text("Sign in with Apple or your email. Your expenses and budgets back up to your account.")
                    .font(.footnote)
                    .foregroundStyle(Color.dbMuted)
            }

            if isSignedIn {
                signedInProfile
            }

            if mode == .offline && !isSignedIn {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "person.2.slash")
                        .font(.title3)
                        .foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Friends stays locked")
                            .font(.body.weight(.bold))
                        Text("Splitting with friends, shared budgets and backup need an account. Your expenses and budgets work fully offline. Sign in any time from Settings to unlock Friends.")
                            .font(.subheadline)
                    }
                }
                .padding(DBMetrics.cardPadding)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: DBMetrics.cardRadius, style: .continuous))
            }
        }
    }

    private func modeCard(_ value: Mode, title: String, detail: String, systemImage: String) -> some View {
        let isOn = mode == value
        return Button {
            mode = value
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: systemImage)
                    .font(.title2)
                    .foregroundStyle(.tint)
                Text(title)
                    .font(.body.weight(.bold))
                    .foregroundStyle(Color.dbInk)
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(Color.dbMuted)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 130, alignment: .topLeading)
            .background(isOn ? Color.dbBackground : Color.dbSurface, in: RoundedRectangle(cornerRadius: DBMetrics.cardRadius - 4, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: DBMetrics.cardRadius - 4, style: .continuous)
                    .strokeBorder(isOn ? Color.dbAccent : Color.clear, lineWidth: 2)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier(value == .online ? "onboarding.signIn" : "onboarding.offline")
    }

    private var signedInProfile: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Signed in. Your data backs up to your account.", systemImage: "checkmark.circle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.dbPositive)

            HStack(spacing: 14) {
                ProfileAvatar(name: name.isEmpty ? profile.displayName : name, username: normalizedUsername.isEmpty ? nil : normalizedUsername, photo: profile.photo, size: 64)
                    .overlay {
                        if isSavingPhoto {
                            ProgressView()
                        }
                    }
                Button(profile.photo == nil ? "Add Photo" : "Change Photo", systemImage: profile.photo == nil ? "plus" : "pencil") {
                    showingPhotoPicker = true
                }
                .dbSecondaryButton()
                .disabled(isSavingPhoto)
            }

            VStack(spacing: 0) {
                LabeledContent("Name") {
                    TextField("Your name", text: $name)
                        .multilineTextAlignment(.trailing)
                        .textContentType(.name)
                }
                .frame(minHeight: 48)
                Divider()
                LabeledContent("Username") {
                    HStack(spacing: 2) {
                        Text("@")
                            .foregroundStyle(Color.dbMuted)
                        TextField("username", text: $username)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.asciiCapable)
                            .textContentType(.username)
                    }
                }
                .frame(minHeight: 48)
            }
            .padding(.horizontal, DBMetrics.cardPadding)
            .background(Color.dbSurface, in: RoundedRectangle(cornerRadius: DBMetrics.cardRadius, style: .continuous))

            Text(usernameIsValid || normalizedUsername.isEmpty
                 ? "Friends find you by your username to send a request. 3 to 20 letters, numbers or underscores."
                 : "Use 3 to 20 letters, numbers or underscores.")
                .font(.footnote)
                .foregroundStyle(Color.dbMuted)

            Toggle(isOn: $discoverable) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Let people find me by search")
                    Text("When off, people can still add you by typing your full username. Your email is never shown.")
                        .font(.footnote)
                        .foregroundStyle(Color.dbMuted)
                }
            }
            .padding(DBMetrics.cardPadding)
            .background(Color.dbSurface, in: RoundedRectangle(cornerRadius: DBMetrics.cardRadius, style: .continuous))
        }
    }

    // MARK: Budgets

    private var budgetOptions: [String] {
        let existing = Set(groups.map { $0.name.lowercased() })
        let suggested = Self.suggestions.filter { !existing.contains($0.lowercased()) }
        let custom = picked.filter { name in !suggested.contains(name) }
        return suggested + custom
    }

    /// The colour each picked budget will get, so the preview matches what's created.
    private var pickedColors: [String: String] {
        let names = OnboardingProgress.colorNames(forNew: picked.count, used: groups.map(\.colorName), existingCount: groups.count)
        return Dictionary(uniqueKeysWithValues: zip(picked, names))
    }

    private var budgetsStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            title("Set up budgets", "Pick what you spend on. Add a limit now, or leave it empty to only track.")

            if !groups.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel("Your budgets")
                    VStack(spacing: 0) {
                        ForEach(groups) { group in
                            HStack(spacing: DBMetrics.rowSpacing) {
                                GroupIcon(group: group, size: 32)
                                Text(group.name)
                                Spacer()
                                Text(limitText(for: group))
                                    .foregroundStyle(Color.dbMuted)
                                    .dbNumberStyle()
                            }
                            .frame(minHeight: 48)
                        }
                    }
                    .padding(.horizontal, DBMetrics.cardPadding)
                    .background(Color.dbSurface, in: RoundedRectangle(cornerRadius: DBMetrics.cardRadius, style: .continuous))
                }
            }

            Picker("Period", selection: $period) {
                ForEach(BudgetPeriod.allCases, id: \.self) { period in
                    Text(period.rawValue).tag(period)
                }
            }
            .pickerStyle(.segmented)

            VStack(spacing: 10) {
                ForEach(budgetOptions, id: \.self) { option in
                    budgetOption(option)
                }
            }

            HStack(spacing: 8) {
                TextField("Add your own", text: $customName)
                    .textInputAutocapitalization(.words)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .background(Color.dbSurface, in: RoundedRectangle(cornerRadius: DBMetrics.fieldRadius, style: .continuous))
                    .onSubmit(addCustom)
                Button("Add", systemImage: "plus", action: addCustom)
                    .dbSecondaryButton()
                    .controlSize(.large)
                    .disabled(customName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    private func budgetOption(_ option: String) -> some View {
        let isOn = picked.contains(option)
        let color = isOn ? (GroupStyle.color(named: pickedColors[option]) ?? .blue) : Color.dbMuted
        return VStack(alignment: .leading, spacing: 10) {
            Button {
                if isOn {
                    picked.removeAll { $0 == option }
                } else {
                    picked.append(option)
                }
            } label: {
                HStack(spacing: DBMetrics.rowSpacing) {
                    GroupIcon(name: option, iconName: GroupStyle.defaultIconName(for: option), color: color, size: 36)
                    Text(option)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.dbInk)
                    Spacer()
                    Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(isOn ? Color.dbAccent : Color.dbSeparator)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isOn ? .isSelected : [])

            if isOn {
                HStack(spacing: 8) {
                    Text("Limit")
                        .font(.subheadline)
                        .foregroundStyle(Color.dbMuted)
                    Spacer()
                    TextField("No limit", text: Binding(
                        get: { amounts[option] ?? "" },
                        set: { amounts[option] = $0 }
                    ))
                    .dbAmountField()
                    .frame(width: 150)
                    Text("/ \(period.rawValue.lowercased())")
                        .font(.footnote)
                        .foregroundStyle(Color.dbMuted)
                        .frame(width: 50, alignment: .leading)
                }
                .padding(.leading, 48)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(isOn ? Color.dbBackground : Color.dbSurface, in: RoundedRectangle(cornerRadius: DBMetrics.cardRadius - 4, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: DBMetrics.cardRadius - 4, style: .continuous)
                .strokeBorder(isOn ? Color.dbAccent : Color.clear, lineWidth: 1.5)
        }
    }

    private func limitText(for group: ExpenseGroup) -> String {
        if let fixed = group.fixedLimit {
            return "\(fixed.formatted(.currency(code: AppCurrency.code))) total"
        }
        guard let limit = groupLimit(for: group, period: period, budgets: budgets) else { return "No limit" }
        return "\(limit.formatted(.currency(code: AppCurrency.code))) / \(period.rawValue.lowercased())"
    }

    private func addCustom() {
        let trimmed = customName.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        let taken = groups.map(\.name) + picked
        if !taken.contains(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            picked.append(trimmed)
        }
        customName = ""
    }

    private func createBudgets() {
        guard !picked.isEmpty else { return }
        let colors = pickedColors
        for option in picked {
            let group = ExpenseGroup(name: option)
            group.iconName = GroupStyle.defaultIconName(for: option)
            group.colorName = colors[option]
            DataStore.insert(group, into: modelContext)
            if let amount = ExpenseDraft.parse(amounts[option] ?? ""), amount > 0 {
                setGroupLimit(amount, per: period, for: group, budgets: budgets, in: modelContext)
            }
        }
        DataStore.commit(modelContext)
        createdBudgets += picked.count
        picked = []
        amounts = [:]
    }

    // MARK: Apple Pay

    /// Nothing captured yet and the steps not opened in this run.
    private var offersApplePaySetup: Bool {
        applePayStatus.state() == .notSetUp && !openedApplePaySetup
    }

    private var applePayStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            title("Log Apple Pay payments automatically", "Pay as usual, and DebtsBook notes the shop and the amount for you.")

            VStack(spacing: 0) {
                applePayRow("Pay with Apple Pay", detail: "In a shop, with any card in your Wallet", systemImage: "wave.3.right")
                Divider()
                applePayRow("Find it in Expenses › Pending", detail: "The shop and amount are already filled in", systemImage: "tray.and.arrow.down")
                Divider()
                applePayRow("Log it or dismiss it", detail: "Nothing counts until you say so", systemImage: "checkmark.circle")
            }
            .padding(.horizontal, DBMetrics.cardPadding)
            .background(Color.dbSurface, in: RoundedRectangle(cornerRadius: DBMetrics.cardRadius, style: .continuous))

            if offersApplePaySetup {
                Text("You set it up once, in Apple's Shortcuts app. We'll show you each step. You can also do it later from Settings › Apple Pay Import.")
                    .font(.footnote)
                    .foregroundStyle(Color.dbMuted)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Text(applePayStatus.state() == .notSetUp
                         ? "Once the automation is on, your next Apple Pay payment shows up in Pending."
                         : "Apple Pay Import: \(applePayStatus.settingsCaption())")
                        .font(.subheadline)
                        .accessibilityIdentifier("onboarding.applePayStatus")
                    Button {
                        openApplePaySetup()
                    } label: {
                        Label("See the Steps Again", systemImage: "list.number")
                            .frame(maxWidth: .infinity)
                    }
                    .dbSecondaryButton()
                }
                .padding(DBMetrics.cardPadding)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.dbSurface, in: RoundedRectangle(cornerRadius: DBMetrics.cardRadius, style: .continuous))
            }
        }
    }

    private func applePayRow(_ title: String, detail: String, systemImage: String) -> some View {
        HStack(spacing: DBMetrics.rowSpacing) {
            Image(systemName: systemImage)
                .font(.headline)
                .foregroundStyle(.tint)
                .frame(width: 36, height: 36)
                .background(Color.dbBrandTint, in: RoundedRectangle.dbTile(size: 36))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body.weight(.semibold))
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(Color.dbMuted)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 12)
    }

    private func openApplePaySetup() {
        openedApplePaySetup = true
        showingApplePaySetup = true
    }

    // MARK: Friends

    private var connectedFriends: [Friend] {
        friends.filter { $0.linkedUserID != nil && $0.connectionID != nil }
    }

    private var friendsStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            title("Add friends", "Find people by username. Once they accept, you see the same shared expenses and can plan budgets together.")

            if !friends.isEmpty {
                VStack(spacing: 0) {
                    ForEach(friends) { friend in
                        HStack(spacing: DBMetrics.rowSpacing) {
                            FriendAvatar(name: friend.name, photoData: friend.displayPhoto, iconName: friend.iconName, size: 36)
                            Text(friend.name)
                            Spacer()
                            Text(status(of: friend))
                                .font(.subheadline)
                                .foregroundStyle(friend.linkedUserID != nil ? Color.dbPositive : Color.dbMuted)
                        }
                        .frame(minHeight: 52)
                    }
                }
                .padding(.horizontal, DBMetrics.cardPadding)
                .background(Color.dbSurface, in: RoundedRectangle(cornerRadius: DBMetrics.cardRadius, style: .continuous))
            }

            HStack(spacing: 10) {
                Button {
                    showingFriendNew = true
                } label: {
                    Label("Add a Friend", systemImage: "person.badge.plus")
                        .frame(maxWidth: .infinity)
                }
                Button {
                    showingRedeem = true
                } label: {
                    Label("Invite Code", systemImage: "ticket")
                        .frame(maxWidth: .infinity)
                }
            }
            .dbSecondaryButton()
            .controlSize(.large)

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: DBMetrics.rowSpacing) {
                    IconTile(systemName: "person.2.fill", color: .dbPositive)
                        .scaleEffect(0.56)
                        .frame(width: 40, height: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Share a budget")
                            .font(.body.weight(.semibold))
                        Text(sharedCaption)
                            .font(.footnote)
                            .foregroundStyle(Color.dbMuted)
                    }
                }
                if !connectedFriends.isEmpty {
                    Button {
                        showingSharedBudget = true
                    } label: {
                        Label("Share a Budget", systemImage: "person.2.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .dbSecondaryButton()
                }
            }
            .padding(DBMetrics.cardPadding)
            .background(Color.dbSurface, in: RoundedRectangle(cornerRadius: DBMetrics.cardRadius, style: .continuous))
        }
    }

    private var sharedCaption: String {
        if connectedFriends.isEmpty {
            return "Once a friend accepts your request, you can plan a budget together, like groceries."
        }
        let count = sharedBudgets.budgets.count
        if count > 0 {
            return count == 1 ? "1 shared budget so far. Add another any time." : "\(count) shared budgets so far. Add another any time."
        }
        return "Plan a budget together with a connected friend."
    }

    private func status(of friend: Friend) -> String {
        if friend.linkedUserID != nil {
            return "Connected"
        }
        if friend.connectionID != nil {
            return "Request sent"
        }
        return "Not connected"
    }

    // MARK: Done

    private var done: some View {
        VStack(alignment: .leading, spacing: 24) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    IconTile(systemName: "checkmark", color: .dbPositive)
                        .padding(.top, 40)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("You're all set")
                            .font(.largeTitle.weight(.heavy))
                        Text("Here's what you set up. Change any of it later.")
                            .foregroundStyle(Color.dbMuted)
                    }
                    VStack(spacing: 0) {
                        summaryRow("Profile", value: profileSummary, isDone: true)
                        Divider()
                        summaryRow("Budgets", value: budgetSummary, isDone: !groups.isEmpty)
                        Divider()
                        summaryRow("Apple Pay", value: OnboardingProgress.applePaySummary(status: applePayStatus, openedSetup: openedApplePaySetup), isDone: applePayStatus.state() != .notSetUp)
                        Divider()
                        summaryRow("Friends", value: friendSummary, isDone: !friends.isEmpty)
                    }
                    .padding(.horizontal, DBMetrics.cardPadding)
                    .background(Color.dbSurface, in: RoundedRectangle(cornerRadius: DBMetrics.cardRadius, style: .continuous))
                    Text("Run this again any time from Settings › Setup guide.")
                        .font(.footnote)
                        .foregroundStyle(Color.dbMuted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            Button {
                completed = true
                dismiss()
            } label: {
                Label("Start Using DebtsBook", systemImage: "arrow.right")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .accessibilityIdentifier("onboarding.finish")
        }
        .padding(24)
    }

    private func summaryRow(_ title: String, value: String, isDone: Bool) -> some View {
        HStack(spacing: DBMetrics.rowSpacing) {
            Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(isDone ? Color.dbPositive : Color.dbSeparator)
            Text(title)
                .font(.body.weight(.semibold))
            Spacer()
            Text(value)
                .font(.subheadline)
                .foregroundStyle(Color.dbMuted)
                .multilineTextAlignment(.trailing)
        }
        .frame(minHeight: 52)
    }

    private var profileSummary: String {
        guard isSignedIn else { return "Offline on this iPhone" }
        if let username = requests.username {
            return "@\(username)"
        }
        return "Signed in"
    }

    private var budgetSummary: String {
        if groups.isEmpty {
            return "Skipped"
        }
        return groups.count == 1 ? "1 budget" : "\(groups.count) budgets"
    }

    private var friendSummary: String {
        guard isSignedIn else { return "Needs sign in" }
        if friends.isEmpty {
            return "Skipped"
        }
        let connected = connectedFriends.count
        let friendsText = friends.count == 1 ? "1 friend" : "\(friends.count) friends"
        return connected > 0 ? "\(friendsText) · \(connected) connected" : friendsText
    }

    // MARK: Flow

    private func load() {
        if isSignedIn {
            mode = .online
        } else if completed && mode == nil {
            mode = .offline
        }
        if name.isEmpty {
            name = profile.displayName ?? ""
        }
        if username.isEmpty {
            username = requests.username ?? ""
        }
        discoverable = requests.discoverable
    }

    private func next() async {
        if step == .profile && isSignedIn {
            guard await saveProfile() else { return }
        }
        if step == .budgets {
            createBudgets()
        }
        if step == .applePay && offersApplePaySetup {
            openApplePaySetup()
            return
        }
        advance()
    }

    /// Saves name, username and search visibility; stops on the first error.
    private func saveProfile() async -> Bool {
        isSaving = true
        defer { isSaving = false }
        profileError = nil
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedName != (profile.displayName ?? "") {
            guard await profile.setDisplayName(trimmedName) else {
                profileError = profile.lastError
                return false
            }
        }
        if normalizedUsername != requests.username {
            guard await requests.setUsername(normalizedUsername) else {
                profileError = requests.lastError
                return false
            }
        }
        if discoverable != requests.discoverable {
            await requests.setDiscoverable(discoverable)
        }
        return true
    }

    private func advance() {
        let index = stepIndex
        if index + 1 < steps.count {
            step = steps[index + 1]
        } else {
            step = .done
        }
    }

    private func goBack() {
        let index = stepIndex
        if index > 0 {
            step = steps[index - 1]
        } else {
            step = .welcome
        }
    }
}
