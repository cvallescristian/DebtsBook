import SwiftUI
import SwiftData

/// Where your data stands with your account: a status card with Sync Now, the details behind it,
/// and what's backed up.
struct SyncBackupView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var expenses: [Expense]
    @Query private var groups: [ExpenseGroup]
    @Query private var friends: [Friend]
    private var status = SyncStatus.shared
    private var sharedBudgets = SharedBudgetService.shared

    init() {}

    var body: some View {
        // Re-evaluates every minute so "Synced 2 min ago" stays current.
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let summary = SyncStatus.summary(
                isSignedIn: true,
                state: status.state,
                isOnline: status.isOnline,
                pendingChanges: status.pendingChanges,
                lastSyncedAt: status.lastSyncedAt,
                now: context.date
            )
            Form {
                Section {
                    statusCard(summary)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }

                Section {
                    LabeledContent("Last synced", value: lastSyncedText(now: context.date))
                    LabeledContent("Changes waiting", value: status.pendingChanges == 0 ? "None" : "\(status.pendingChanges)")
                    LabeledContent("Connection", value: status.isOnline ? "Online" : "Offline")
                } header: {
                    SectionLabel("Status")
                }
                .dbCardRow()

                Section {
                    LabeledContent("Expenses", value: "\(expenses.count)")
                    LabeledContent("Budgets", value: "\(groups.count)")
                    LabeledContent("Friends", value: friendsText)
                    LabeledContent("Shared budgets", value: "\(sharedBudgets.budgets.count)")
                } header: {
                    SectionLabel("What's Backed Up")
                } footer: {
                    Text("Everything syncs to your account when you make a change, open the app or come back online. Shared expenses also update on your friend's phone.")
                }
                .dbCardRow()
            }
            .dbScreenBackground()
        }
        .navigationTitle("Sync & Backup")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var friendsText: String {
        let connected = friends.filter { $0.linkedUserID != nil }.count
        return connected > 0 ? "\(friends.count) · \(connected) connected" : "\(friends.count)"
    }

    private func lastSyncedText(now: Date) -> String {
        guard let lastSyncedAt = status.lastSyncedAt else { return "Not yet" }
        if now.timeIntervalSince(lastSyncedAt) < 60 {
            return "Just now"
        }
        return lastSyncedAt.formatted(.relative(presentation: .named, unitsStyle: .abbreviated))
    }

    private func statusCard(_ summary: SyncStatus.Summary) -> some View {
        let tint: Color = summary.isWarning ? .orange : .dbPositive
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: DBMetrics.rowSpacing) {
                Image(systemName: summary.systemImage)
                    .font(.title2.weight(.semibold))
                    .frame(width: 44, height: 44)
                    .background(.white.opacity(0.2), in: RoundedRectangle.dbTile(size: 44))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(headline(summary))
                        .font(.title3.weight(.heavy))
                    Text(summary.text)
                        .font(.subheadline)
                        .opacity(0.9)
                }
            }
            Button {
                Task { await SyncCoordinator.syncAll(into: modelContext) }
            } label: {
                Label(buttonTitle(summary), systemImage: "arrow.triangle.2.circlepath")
                    .frame(maxWidth: .infinity)
                    .foregroundStyle(tint)
            }
            .buttonStyle(.borderedProminent)
            .tint(.white)
            .controlSize(.large)
            .disabled(status.state == .syncing)
            .accessibilityIdentifier("syncNowButton")
        }
        .foregroundStyle(.white)
        .padding(DBMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint, in: RoundedRectangle(cornerRadius: DBMetrics.cardRadius, style: .continuous))
        .accessibilityElement(children: .contain)
    }

    private func headline(_ summary: SyncStatus.Summary) -> String {
        if status.state == .syncing {
            return "Syncing…"
        }
        if summary.isWarning {
            return status.isOnline ? "Couldn't sync" : "Offline"
        }
        if status.pendingChanges > 0 {
            return "Backing up"
        }
        return "Backed up"
    }

    private func buttonTitle(_ summary: SyncStatus.Summary) -> String {
        if status.state == .syncing {
            return "Syncing…"
        }
        return summary.isWarning ? "Try Again" : "Sync Now"
    }
}
