import SwiftUI
import SwiftData

/// Shown when someone signs in with a different account than the one this device's data
/// belongs to. Nothing syncs until they choose.
struct AccountSwitchView: View {

    let onSwitch: () -> Void

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var exportURL: URL?
    @State private var showingEraseConfirmation = false
    @State private var pendingChanges = 0

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                IconTile(systemName: "person.2.badge.gearshape", color: .orange)

                Text("This iPhone Has Data From Another Account")
                    .font(.title2.weight(.heavy))
                    .multilineTextAlignment(.center)

                Text("To use this account, the friends, expenses and budgets on this iPhone will be erased. Your other account's shared data stays safe online.")
                    .foregroundStyle(Color.dbMuted)
                    .multilineTextAlignment(.center)

                if let warning = AccountOwnership.unsyncedWarning(pendingChanges: pendingChanges) {
                    Label(warning, systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.orange)
                        .accessibilityIdentifier("accountSwitch.unsyncedWarning")
                }

                Spacer()

                if let exportURL {
                    ShareLink(item: exportURL) {
                        Label("Export Backup", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity)
                    }
                    .dbSecondaryButton()
                    .controlSize(.large)
                }

                Button(role: .destructive) {
                    showingEraseConfirmation = true
                } label: {
                    Label("Erase and Switch", systemImage: "arrow.triangle.2.circlepath")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.dbDestructive)
                .controlSize(.large)

                Button("Cancel and Sign Out", systemImage: "rectangle.portrait.and.arrow.right") {
                    Task {
                        await AuthService.shared.signOut()
                        dismiss()
                    }
                }
                .controlSize(.large)
            }
            .padding()
            .confirmationDialog("Erase all data on this iPhone?", isPresented: $showingEraseConfirmation, titleVisibility: .visible) {
                Button("Erase All Data", role: .destructive) {
                    AccountOwnership.eraseLocalData(in: modelContext)
                    onSwitch()
                }
            } message: {
                Text(AccountOwnership.eraseConfirmationMessage(pendingChanges: pendingChanges))
            }
        }
        .onAppear {
            pendingChanges = SyncStatus.countPending(in: modelContext)
            exportURL = try? BackupService.exportData(context: modelContext)
        }
        .onDisappear {
            if let exportURL {
                try? FileManager.default.removeItem(at: exportURL)
            }
        }
        .presentationBackground(Color.dbBackground)
    }
}

#Preview {
    AccountSwitchView(onSwitch: {})
        .modelContainer(PreviewSampleData.container)
}
