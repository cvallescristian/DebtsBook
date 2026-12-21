import SwiftUI
import SwiftData
import Auth
import UniformTypeIdentifiers
import UIKit

private enum SettingsRoute: Hashable {
    case profile
    case appIcon
    case currency
    case notifications
    case applePayImport
    case sync
    case security
}

struct SettingsView: View {

    @State private var path: [SettingsRoute] = []
    @Environment(\.tabReselectCount) private var tabReselectCount

    @AppStorage("appearanceMode") private var appearanceMode: AppearanceMode = .system
    @AppStorage(AppLock.requireFaceIDKey) private var requireFaceID: Bool = false
    @AppStorage(AppLock.delayKey) private var lockDelay = 0
    @AppStorage(NotificationService.friendRequestsKey) private var notifyFriendRequests = true
    @AppStorage(NotificationService.remindersKey) private var notifyReminders = true
    @AppStorage(NotificationService.expenseChangesKey) private var notifyExpenseChanges = true
    @AppStorage(NotificationService.paidKey) private var notifyPaid = true
    @AppStorage(NotificationService.settledUpKey) private var notifySettledUp = true
    @AppStorage(NotificationService.budgetsKey) private var notifyBudgets = true
    @AppStorage(NotificationService.pendingReviewKey) private var notifyPendingReview = true
    @AppStorage(NotificationService.eachPaymentKey) private var notifyEachPayment = false
    private var syncStatus = SyncStatus.shared
    @AppStorage(NotificationService.enabledKey) private var notifyFriendChanges: Bool = false
    @Environment(\.modelContext) private var modelContext
    @State private var showingDeleteExpensesConfirmation = false
    @State private var showingResetAppConfirmation = false
    @State private var authService = AuthService.shared
    @State private var exportURL: URL?
    @State private var showingExportShareSheet = false
    @State private var showingImporter = false
    @State private var importResultMessage: String?
    @State private var showingImportResult = false
    @State private var showingSignIn = false
    @State private var showingOnboarding = false
    /// After Reset App the setup runs as on a fresh install (no Close button).
    @State private var onboardingIsFresh = false
    @State private var didResetApp = false
    @AppStorage(OnboardingProgress.completedKey) private var onboardingCompleted = false
    @AppStorage(OnboardingProgress.cardHiddenKey) private var setupCardHidden = false
    @Query private var groups: [ExpenseGroup]
    @Query private var friends: [Friend]
    @Bindable private var personalization = Personalization.shared

    private var setupProgress: (done: Int, total: Int) {
        OnboardingProgress.count(
            completed: onboardingCompleted,
            signedIn: authService.isSignedIn,
            hasBudgets: !groups.isEmpty,
            hasLinkedFriend: friends.contains { $0.connectionID != nil }
        )
    }

    private var nextSetupStep: String {
        if !onboardingCompleted {
            return "Next: your profile."
        }
        if groups.isEmpty {
            return "Next: set up your budgets."
        }
        return "Next: add friends and share a budget."
    }

    private var gettingStartedSection: some View {
        let progress = setupProgress
        return Section {
            if progress.done < progress.total && !setupCardHidden {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Finish setting up")
                                .font(.subheadline)
                                .foregroundStyle(Color.dbMuted)
                            Text("\(progress.done) of \(progress.total) steps done")
                                .font(.title3.weight(.heavy))
                        }
                        Spacer()
                        Button("Hide", systemImage: "xmark") {
                            setupCardHidden = true
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityLabel("Hide setup card")
                    }
                    ProgressView(value: Double(progress.done), total: Double(progress.total))
                        .tint(.dbAccent)
                    Text(nextSetupStep)
                        .font(.footnote)
                        .foregroundStyle(Color.dbMuted)
                    Button {
                        onboardingIsFresh = false
                        showingOnboarding = true
                    } label: {
                        // Built by hand: a Label in a list row hides its icon and clipped the text at large sizes.
                        HStack(spacing: 8) {
                            Image(systemName: "arrow.right")
                            Text("Continue Setup")
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(.vertical, 6)
            }
            Button {
                onboardingIsFresh = false
                showingOnboarding = true
            } label: {
                LabeledContent {
                    Text("\(progress.done) of \(progress.total)")
                } label: {
                    SettingsRowLabel(title: "Setup guide", systemImage: "checklist", colorName: "blue")
                }
            }
            .tint(.primary)
            .accessibilityIdentifier("setupGuideLink")
        } header: {
            SectionLabel("Getting Started")
        } footer: {
            Text("Go through the welcome steps again: profile, budgets and friends. Nothing you already set up is lost.")
        }
        .dbCardRow()
    }

    /// "2.0 (45)" from the bundle.
    private static var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }

    private var notificationsText: String {
        // Reads the stored switches so the row updates when they change.
        _ = (notifyFriendRequests, notifyReminders, notifyExpenseChanges, notifyPaid, notifySettledUp, notifyBudgets, notifyPendingReview, notifyEachPayment)
        return NotificationSummary.text(enabled: notifyFriendChanges, signedIn: authService.isSignedIn)
    }

    private var securityText: String {
        guard requireFaceID else { return "Off" }
        return lockDelay == 0 ? "Face ID" : "Face ID · \(AppLock.label(forDelay: lockDelay).replacingOccurrences(of: "After ", with: ""))"
    }

    /// Sync, notifications and security. Sync needs an account; signed out, notifications are only the payment reminder.
    private var accountSection: some View {
        Section {
            if authService.isSignedIn {
                NavigationLink(value: SettingsRoute.sync) {
                    TimelineView(.periodic(from: .now, by: 60)) { context in
                        let summary = SyncStatus.summary(
                            isSignedIn: true,
                            state: syncStatus.state,
                            isOnline: syncStatus.isOnline,
                            pendingChanges: syncStatus.pendingChanges,
                            lastSyncedAt: syncStatus.lastSyncedAt,
                            now: context.date
                        )
                        LabeledContent {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(summary.isWarning ? Color.orange : Color.dbPositive)
                                    .frame(width: 8, height: 8)
                                Text(summary.text)
                                    .lineLimit(1)
                            }
                        } label: {
                            SettingsRowLabel(title: "Sync & Backup", systemImage: "icloud.fill", colorName: "green")
                        }
                    }
                }
                .accessibilityIdentifier("syncLink")
            }
            NavigationLink(value: SettingsRoute.notifications) {
                LabeledContent {
                    Text(notificationsText)
                } label: {
                    SettingsRowLabel(title: "Notifications", systemImage: "bell.fill", colorName: "red")
                }
            }
            .accessibilityIdentifier("notificationSettingsLink")
            NavigationLink(value: SettingsRoute.security) {
                LabeledContent {
                    Text(securityText)
                } label: {
                    SettingsRowLabel(title: "Security", systemImage: "lock.fill", colorName: "indigo")
                }
            }
            .accessibilityIdentifier("securityLink")
        } header: {
            SectionLabel(authService.isSignedIn ? "Account & Sync" : "Notifications & Security")
        }
        .dbCardRow()
    }

    var body: some View {
        NavigationStack(path: $path) {
            Form {
                Section {
                    if authService.isSignedIn {
                        NavigationLink(value: SettingsRoute.profile) {
                            ProfileCard(onSignIn: {})
                        }
                        .accessibilityIdentifier("profileLink")
                    } else {
                        ProfileCard(onSignIn: { showingSignIn = true })
                    }
                }
                .dbCardRow()
                accountSection
                gettingStartedSection
                Section {
                    Picker("Appearance", selection: $appearanceMode) {
                        ForEach(AppearanceMode.allCases) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    AccentPickerRow()
                    NavigationLink(value: SettingsRoute.appIcon) {
                        LabeledContent {
                            Text(AppIconChanger.current.name)
                        } label: {
                            Label {
                                Text("App icon")
                            } icon: {
                                AppIconPreview(theme: AppIconChanger.current, size: 28)
                            }
                        }
                    }
                } header: {
                    SectionLabel("Appearance")
                }
                .dbCardRow()
                Section {
                    NavigationLink(value: SettingsRoute.currency) {
                        LabeledContent {
                            Text("\(personalization.currencyCode) · \(AppCurrency.symbol(for: personalization.currencyCode))")
                        } label: {
                            SettingsRowLabel(title: "Currency", systemImage: "globe", colorName: "teal")
                        }
                    }
                    .accessibilityIdentifier("currencyLink")
                    NavigationLink(value: SettingsRoute.applePayImport) {
                        SettingsRowLabel(title: "Apple Pay Import", caption: ApplePayCaptureStatus.load().settingsCaption(), systemImage: "creditcard.fill", colorName: "orange")
                    }
                    .accessibilityIdentifier("applePayImportLink")
                } header: {
                    SectionLabel("Money")
                } footer: {
                    Text("Apple Pay Import turns card payments into expenses waiting for review.")
                }
                .dbCardRow()
                Section {
                    Button {
                        exportURL = try? BackupService.exportData(context: modelContext)
                        showingExportShareSheet = exportURL != nil
                    } label: {
                        SettingsRowLabel(title: "Export Data", systemImage: "square.and.arrow.up", colorName: "brown")
                    }
                    // Like every other row: black title, not button blue.
                    .tint(.primary)
                    // Signed in, the account is the backup: importing would upload duplicates.
                    if !authService.isSignedIn {
                        Button {
                            showingImporter = true
                        } label: {
                            SettingsRowLabel(title: "Import Data", systemImage: "square.and.arrow.down", colorName: "brown")
                        }
                        // Like every other row: black title, not button blue.
                        .tint(.primary)
                    }
                } header: {
                    SectionLabel("Your Data")
                } footer: {
                    if authService.isSignedIn {
                        Text("Everything is backed up to your account. Export also saves a file with all your friends, expenses, budgets and activity. Import is available when signed out.")
                    } else {
                        Text("Export saves a file with all your friends, expenses, budgets and activity. Import adds records from a file you exported before.")
                    }
                }
                .dbCardRow()
                Section {
                    LabeledContent("Version", value: Self.versionText)
                } header: {
                    SectionLabel("About")
                }
                .dbCardRow()
                Section {
                    Button(role: .destructive) {
                        showingDeleteExpensesConfirmation = true
                    } label: {
                        DestructiveLabel("Delete All Expenses", systemImage: "trash")
                    }
                    Button(role: .destructive) {
                        showingResetAppConfirmation = true
                    } label: {
                        DestructiveLabel("Reset App", systemImage: "arrow.counterclockwise")
                    }
                } header: {
                    SectionLabel("Danger Zone")
                } footer: {
                    if authService.isSignedIn {
                        Text("Delete All Expenses also deletes their activity. Reset App erases all friends, budgets, expenses and activity on this iPhone. To delete your account, open your profile.")
                    } else {
                        Text("Delete All Expenses also deletes their activity. Reset App erases all friends, budgets, expenses and activity on this iPhone.")
                    }
                }
                .dbCardRow()
            }
            .confirmationModal(
                isPresented: $showingDeleteExpensesConfirmation,
                title: "Delete all expenses?",
                message: "This also deletes all activity. This action cannot be undone.",
                confirmLabel: "Delete All Expenses",
                successMessage: "All expenses deleted"
            ) {
                await deleteAllExpenses()
                return true
            }
            .confirmationModal(
                isPresented: $showingResetAppConfirmation,
                title: "Reset the app?",
                message: "This permanently deletes all friends, expenses, and activity. This action cannot be undone.",
                confirmLabel: "Reset App",
                confirmIcon: "arrow.counterclockwise",
                successMessage: "App reset",
                onConfirm: {
                    await resetApp()
                    return true
                },
                onDismiss: {
                    // Reset means starting from zero, so the welcome setup opens again.
                    guard didResetApp else { return }
                    didResetApp = false
                    onboardingIsFresh = true
                    showingOnboarding = true
                }
            )
            .fileImporter(isPresented: $showingImporter, allowedContentTypes: [.json]) { result in
                switch result {
                case .success(let url):
                    do {
                        try BackupService.importData(from: url, into: modelContext)
                        importResultMessage = "Import complete."
                    } catch {
                        importResultMessage = "Import failed: \(error.localizedDescription)"
                    }
                case .failure(let error):
                    importResultMessage = "Import failed: \(error.localizedDescription)"
                }
                showingImportResult = true
            }
            .alert("Import Data", isPresented: $showingImportResult) {
                Button("OK") {}
            } message: {
                Text(importResultMessage ?? "")
            }
            .sheet(isPresented: $showingExportShareSheet, onDismiss: cleanupExport) {
                if let exportURL {
                    ShareSheet(activityItems: [exportURL])
                }
            }
            .sheet(isPresented: $showingSignIn) {
                SignInRequiredView()
            }
            .fullScreenCover(isPresented: $showingOnboarding) {
                OnboardingView(isRerun: !onboardingIsFresh)
            }
            .dbScreenBackground()
            .navigationTitle("Settings")
            .navigationDestination(for: SettingsRoute.self) { route in
                switch route {
                case .profile:
                    ProfileView()
                case .appIcon:
                    AppIconView()
                case .currency:
                    CurrencyView()
                case .notifications:
                    NotificationSettingsView()
                case .applePayImport:
                    ApplePayImportView()
                case .sync:
                    SyncBackupView()
                case .security:
                    SecurityView()
                }
            }
            .onChange(of: tabReselectCount) {
                path.removeAll()
            }
            // Signing out from Profile returns to Settings.
            .onChange(of: authService.isSignedIn) { _, isSignedIn in
                if !isSignedIn {
                    path.removeAll()
                }
            }
        }
    }

    private func cleanupExport() {
        if let exportURL {
            try? FileManager.default.removeItem(at: exportURL)
        }
        exportURL = nil
    }

    private func deleteAllExpenses() async {
        await deleteSyncedRemoteData()
        deleteAll(Expense.self)
        deleteAll(Activity.self)
    }

    private func resetApp() async {
        let friends = (try? modelContext.fetch(FetchDescriptor<Friend>())) ?? []
        for friend in friends where friend.connectionID != nil {
            _ = await ConnectService.shared.disconnect(friend: friend, context: modelContext)
            await FriendSyncService.shared.delete(friend: friend)
        }
        deleteAll(Expense.self)
        deleteAll(Activity.self)
        deleteAll(Friend.self)
        deleteAll(ExpenseGroup.self)
        deleteAll(Budget.self)
        deleteAll(PendingExpense.self)
        AccountOwnership.owner = nil
        onboardingCompleted = false
        setupCardHidden = false
        didResetApp = true
    }

    /// Best-effort remote cleanup for expenses/activities of connected friends, without
    /// tearing down the connection itself (unlike resetApp, this keeps friends connected).
    private func deleteSyncedRemoteData() async {
        let expenses = (try? modelContext.fetch(FetchDescriptor<Expense>())) ?? []
        for expense in expenses {
            if let remoteID = expense.remoteID, expense.friend?.linkedUserID != nil {
                await ExpenseSyncService.shared.delete(remoteID: remoteID)
            }
        }
        let activities = (try? modelContext.fetch(FetchDescriptor<Activity>())) ?? []
        for activity in activities {
            if let remoteID = activity.remoteID, activity.friend?.linkedUserID != nil {
                await ActivitySyncService.shared.delete(remoteID: remoteID)
            }
        }
    }

    /// Fetches and deletes every instance individually instead of using the batch `delete(model:)`
    /// API, which can silently skip rows with nil optional relationships (e.g. personal expenses'
    /// activities, which have no friend).
    private func deleteAll<T: PersistentModel>(_ type: T.Type) {
        let objects = (try? modelContext.fetch(FetchDescriptor<T>())) ?? []
        DataStore.deleteAll(objects, from: modelContext)
    }
}


struct ShareSheet: UIViewControllerRepresentable {
    let activityItems: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

#Preview {
    SettingsView()
        .modelContainer(PreviewSampleData.container)
}
