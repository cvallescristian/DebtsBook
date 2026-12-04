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
}

struct SettingsView: View {

    @State private var path: [SettingsRoute] = []
    @Environment(\.tabReselectCount) private var tabReselectCount

    @AppStorage("appearanceMode") private var appearanceMode: AppearanceMode = .system
    @AppStorage("requireFaceID") private var requireFaceID: Bool = false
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
    @Bindable private var personalization = Personalization.shared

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
                            Label("Currency", systemImage: "globe")
                        }
                    }
                    .accessibilityIdentifier("currencyLink")
                    NavigationLink(value: SettingsRoute.applePayImport) {
                        Label("Apple Pay Import", systemImage: "creditcard")
                    }
                } header: {
                    SectionLabel("Money")
                } footer: {
                    Text("Apple Pay Import turns card payments into expenses waiting for review.")
                }
                .dbCardRow()
                Section {
                    // Pushes only come from connected friends, which need an account.
                    if authService.isSignedIn {
                        NavigationLink(value: SettingsRoute.notifications) {
                            LabeledContent {
                                Text(notifyFriendChanges ? "On" : "Off")
                            } label: {
                                Label("Notifications", systemImage: "bell")
                            }
                        }
                        .accessibilityIdentifier("notificationSettingsLink")
                    }
                    Toggle(isOn: $requireFaceID) {
                        Label("Require Face ID", systemImage: "faceid")
                    }
                } header: {
                    SectionLabel(authService.isSignedIn ? "Notifications & Privacy" : "Privacy")
                } footer: {
                    if authService.isSignedIn {
                        Text("Get a push when a connected friend adds, edits or settles a shared expense.")
                    }
                }
                .dbCardRow()
                Section {
                    Button {
                        exportURL = try? BackupService.exportData(context: modelContext)
                        showingExportShareSheet = exportURL != nil
                    } label: {
                        Label("Export Data", systemImage: "square.and.arrow.up")
                    }
                    // Signed in, the account is the backup: importing would upload duplicates.
                    if !authService.isSignedIn {
                        Button {
                            showingImporter = true
                        } label: {
                            Label("Import Data", systemImage: "square.and.arrow.down")
                        }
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
                successMessage: "App reset"
            ) {
                await resetApp()
                return true
            }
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


private struct ShareSheet: UIViewControllerRepresentable {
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
