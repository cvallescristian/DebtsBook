import SwiftUI
import SwiftData
import Auth
import UniformTypeIdentifiers
import UIKit

private enum SettingsRoute: Hashable {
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
    @State private var showingDeleteAccount = false
    @State private var showingUsername = false
    @State private var requests = FriendRequestService.shared

    var body: some View {
        NavigationStack(path: $path) {
            Form {
                Section {
                    SyncStatusRow(isSignedIn: authService.isSignedIn)
                    if let email = authService.session?.user.email {
                        Text(email)
                            .foregroundStyle(Color.dbMuted)
                        Button {
                            showingUsername = true
                        } label: {
                            LabeledContent("Username") {
                                Text(requests.username.map { "@\($0)" } ?? "Set a username")
                                    .foregroundStyle(requests.username == nil ? Color.accentColor : Color.dbMuted)
                            }
                        }
                        .tint(.primary)
                        Button("Sign Out", role: .destructive) {
                            Task { await authService.signOut() }
                        }
                    } else {
                        Button("Sign In") {
                            showingSignIn = true
                        }
                    }
                } header: {
                    SectionLabel("Account")
                } footer: {
                    if authService.session == nil {
                        Text("Sign in to connect and share expenses with friends who also use DebtsBook.")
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
                } header: {
                    SectionLabel("Appearance")
                }
                .dbCardRow()
                Section {
                    NavigationLink(value: SettingsRoute.notifications) {
                        LabeledContent {
                            Text(notifyFriendChanges ? "On" : "Off")
                        } label: {
                            Label("Notifications", systemImage: "bell")
                        }
                    }
                    .accessibilityIdentifier("notificationSettingsLink")
                } footer: {
                    Text("Get notified when a connected friend adds, edits, or settles a shared expense.")
                }
                .dbCardRow()
                Section {
                    NavigationLink(value: SettingsRoute.applePayImport) {
                        Label("Apple Pay Import", systemImage: "creditcard")
                    }
                } footer: {
                    Text("Turn Apple Pay payments into pending expenses automatically.")
                }
                .dbCardRow()
                Section {
                    Toggle("Require Face ID", isOn: $requireFaceID)
                } header: {
                    SectionLabel("Security")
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
                    SectionLabel("Backup")
                } footer: {
                    if authService.isSignedIn {
                        Text("Your data is backed up to your account. Export saves a JSON snapshot of your friends, expenses, budgets, and activity.")
                    } else {
                        Text("Export saves a JSON file with all your friends, expenses, budgets, and activity. Import adds records from a previously exported file.")
                    }
                }
                .dbCardRow()
                Section {
                    Button("Delete All Expenses", role: .destructive) {
                        showingDeleteExpensesConfirmation = true
                    }
                    Button("Reset App", role: .destructive) {
                        showingResetAppConfirmation = true
                    }
                    if authService.isSignedIn {
                        Button("Delete Account", role: .destructive) {
                            showingDeleteAccount = true
                        }
                    }
                } header: {
                    SectionLabel("Danger Zone")
                } footer: {
                    if authService.isSignedIn {
                        Text("Deleting all expenses also deletes their activity. Resetting the app permanently deletes all friends, budgets, expenses, and activity. Deleting your account also removes it and all its data from our servers.")
                    } else {
                        Text("Deleting all expenses also deletes their activity. Resetting the app permanently deletes all friends, budgets, expenses, and activity.")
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
            .sheet(isPresented: $showingDeleteAccount) {
                DeleteAccountView()
            }
            .dbScreenBackground()
            .sheet(isPresented: $showingUsername) {
                UsernameSheet()
            }
            .navigationTitle("Settings")
            .navigationDestination(for: SettingsRoute.self) { route in
                switch route {
                case .notifications:
                    NotificationSettingsView()
                case .applePayImport:
                    ApplePayImportView()
                }
            }
            .onChange(of: tabReselectCount) {
                path.removeAll()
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
        for object in objects {
            DataStore.delete(object, from: modelContext)
        }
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
