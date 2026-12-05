import SwiftUI

struct NotificationSettingsView: View {

    @AppStorage(NotificationService.enabledKey) private var isEnabled: Bool = false
    @AppStorage(NotificationService.friendRequestsKey) private var notifyFriendRequests: Bool = true
    @AppStorage(NotificationService.remindersKey) private var notifyReminders: Bool = true
    @AppStorage(NotificationService.expenseChangesKey) private var notifyExpenseChanges: Bool = true
    @AppStorage(NotificationService.paidKey) private var notifyPaid: Bool = true
    @AppStorage(NotificationService.settledUpKey) private var notifySettledUp: Bool = true
    @AppStorage(NotificationService.budgetsKey) private var notifyBudgets: Bool = true

    var body: some View {
        Form {
            Section {
                Toggle("Allow Notifications", isOn: $isEnabled)
                    .fontWeight(.semibold)
                    .onChange(of: isEnabled) { _, isOn in
                        guard isOn else {
                            Task { await NotificationService.shared.disable() }
                            return
                        }
                        Task {
                            if await !NotificationService.shared.enable() {
                                isEnabled = false
                            }
                        }
                    }
            } footer: {
                Text("Pushes come from connected friends only. Your own changes never notify you.")
            }
            .dbCardRow()

            Section {
                toggle("Friend requests", example: "Ana wants to connect", systemImage: "person.badge.plus", colorName: "blue", isOn: $notifyFriendRequests)
                toggle("Reminders", example: "Ana reminded you about what you owe", systemImage: "bell.fill", colorName: "orange", isOn: $notifyReminders)
            } header: {
                SectionLabel("Friends")
            }
            .dbCardRow()
            .disabled(!isEnabled)

            Section {
                toggle("Adds, edits or deletes", example: "Ana added “Dinner”", systemImage: "plus", colorName: "blue", isOn: $notifyExpenseChanges)
                toggle("Marks as paid", example: "Ana marked “Uber” as paid", systemImage: "checkmark", colorName: "green", isOn: $notifyPaid)
                toggle("Settles up", example: "Ana settled up with you", systemImage: "banknote.fill", colorName: "green", isOn: $notifySettledUp)
            } header: {
                SectionLabel("Shared Expenses")
            }
            .dbCardRow()
            .disabled(!isEnabled)

            Section {
                toggle("Budget changes", example: "Ana changed “Groceries”", systemImage: "chart.pie.fill", colorName: "purple", isOn: $notifyBudgets)
            } header: {
                SectionLabel("Shared Budgets")
            }
            .dbCardRow()
            .disabled(!isEnabled)
        }
        .dbScreenBackground()
        .navigationTitle("Notifications")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: notifyFriendRequests) { updatePreferences() }
        .onChange(of: notifyReminders) { updatePreferences() }
        .onChange(of: notifyExpenseChanges) { updatePreferences() }
        .onChange(of: notifyPaid) { updatePreferences() }
        .onChange(of: notifySettledUp) { updatePreferences() }
        .onChange(of: notifyBudgets) { updatePreferences() }
    }

    private func toggle(_ title: String, example: String, systemImage: String, colorName: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: shown(isOn)) {
            SettingsRowLabel(title: title, caption: example, systemImage: systemImage, colorName: colorName)
        }
    }

    /// Reads as off while notifications are off, but keeps the saved choice for when they're turned back on.
    private func shown(_ preference: Binding<Bool>) -> Binding<Bool> {
        Binding(
            get: { isEnabled && preference.wrappedValue },
            set: { preference.wrappedValue = $0 }
        )
    }

    private func updatePreferences() {
        Task { await NotificationService.shared.updatePreferences() }
    }
}

/// How many of the per-type switches are on, for the Settings row.
enum NotificationSummary {
    static let keys = [
        NotificationService.friendRequestsKey,
        NotificationService.remindersKey,
        NotificationService.expenseChangesKey,
        NotificationService.paidKey,
        NotificationService.settledUpKey,
        NotificationService.budgetsKey,
    ]

    static func text(enabled: Bool, defaults: UserDefaults = .standard) -> String {
        guard enabled else { return "Off" }
        let on = keys.filter { NotificationService.isEnabled($0, in: defaults) }.count
        if on == keys.count {
            return "On"
        }
        return "\(on) of \(keys.count) on"
    }
}


#Preview {
    NavigationStack {
        NotificationSettingsView()
    }
}
