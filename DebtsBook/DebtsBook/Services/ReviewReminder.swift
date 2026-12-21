import Foundation
import SwiftData
import UserNotifications

/// When to nudge about pending payments, worked out from their dates alone.
nonisolated struct ReviewReminderPlan: Equatable {
    /// How long a payment waits before the first nudge.
    static let waitDays = 3
    /// At most one nudge every this many days.
    static let repeatDays = 7
    /// Scheduled ahead because the app may not run in between; after these it stays quiet until
    /// the app is opened or another payment arrives.
    static let maxScheduled = 4
    /// Early evening, local time.
    static let hour = 18

    var count: Int
    var dates: [Date]

    /// Nil when nothing is pending. `lastFired` keeps nudges a week apart even when payments
    /// are logged or added in between.
    static func make(pendingDates: [Date], lastFired: Date?, now: Date, calendar: Calendar = .current) -> ReviewReminderPlan? {
        guard let oldest = pendingDates.min(),
              let waited = calendar.date(byAdding: .day, value: waitDays, to: oldest) else { return nil }
        var earliest = max(waited, now.addingTimeInterval(1))
        if let lastFired, let nextAllowed = calendar.date(byAdding: .day, value: repeatDays, to: lastFired) {
            earliest = max(earliest, nextAllowed)
        }
        // nextDate is strictly after its argument; step back so an exact 18:00 counts.
        guard let first = calendar.nextDate(
            after: earliest.addingTimeInterval(-1),
            matching: DateComponents(hour: hour, minute: 0, second: 0),
            matchingPolicy: .nextTime
        ) else { return nil }
        let dates = (0..<maxScheduled).compactMap {
            calendar.date(byAdding: .day, value: $0 * repeatDays, to: first)
        }
        return ReviewReminderPlan(count: pendingDates.count, dates: dates)
    }

    var title: String {
        count == 1 ? "1 payment to review" : "\(count) payments to review"
    }
}

/// Weekly local notification while Apple Pay payments sit in Pending. Nothing leaves the device.
/// Rescheduled whenever data is saved (including by the Shortcuts action in the background).
@MainActor
enum ReviewReminder {
    /// `type` in the notification's userInfo, read by NotificationRoute.
    nonisolated static let routeType = "pendingReview"

    private static let scheduledKey = "reviewReminder.scheduledDates"
    private static let lastFiredKey = "reviewReminder.lastFired"
    private static let identifiers = (0..<ReviewReminderPlan.maxScheduled).map { "pendingReview.\($0)" }

    private static var observer: NSObjectProtocol?
    private static var refreshQueued = false
    /// The plan last handed to iOS, so unrelated saves don't reschedule the same thing.
    private static var appliedPlan: ReviewReminderPlan?

    /// UI tests opt in with -reviewReminders.
    private static var isActive: Bool {
        if TestModelContainer.isRunningTests { return false }
        return !TestModelContainer.isUITesting || ProcessInfo.processInfo.arguments.contains("-reviewReminders")
    }

    /// Needs Allow Notifications as well as its own switch.
    static func isEnabled(in defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: NotificationService.enabledKey)
            && NotificationService.isEnabled(NotificationService.pendingReviewKey, in: defaults)
    }

    static func start(observing context: ModelContext) {
        guard isActive, observer == nil else { return }
        observer = NotificationCenter.default.addObserver(forName: ModelContext.didSave, object: context, queue: nil) { _ in
            MainActor.assumeIsolated {
                // After the save has finished, and once for several saves in a row.
                guard !refreshQueued else { return }
                refreshQueued = true
                Task { @MainActor in
                    refreshQueued = false
                    refresh(from: context, onlyIfChanged: true)
                }
            }
        }
    }

    static func refresh(from context: ModelContext, onlyIfChanged: Bool = false, now: Date = Date()) {
        guard isActive else { return }
        let defaults = UserDefaults.standard
        let lastFired = recordFired(now: now, in: defaults)
        var pending = (try? context.fetch(FetchDescriptor<PendingExpense>())) ?? []
        // Payments that log themselves when the app opens don't need you.
        if !pending.isEmpty, !AutoLogRules.trusted(defaults).isEmpty {
            let expenses = (try? context.fetch(FetchDescriptor<Expense>())) ?? []
            pending.removeAll { AutoLog.willLog($0, expenses: expenses, defaults: defaults) }
        }
        let plan = isEnabled(in: defaults)
            ? ReviewReminderPlan.make(pendingDates: pending.map(\.date), lastFired: lastFired, now: now)
            : nil
        if onlyIfChanged, let plan, plan == appliedPlan { return }
        appliedPlan = plan

        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
        guard let plan else {
            // Nothing left to review: a nudge still in Notification Center is out of date.
            center.removeDeliveredNotifications(withIdentifiers: identifiers)
            defaults.removeObject(forKey: scheduledKey)
            return
        }
        for (identifier, date) in zip(identifiers, plan.dates) {
            let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            center.add(UNNotificationRequest(identifier: identifier, content: content(for: plan), trigger: trigger))
        }
        defaults.set(plan.dates, forKey: scheduledKey)
    }

    /// Called when the app goes to the background.
    static func appDidEnterBackground(context: ModelContext) {
        refresh(from: context)
        // UI tests can't wait days: leaving the app delivers the first nudge at once.
        if TestModelContainer.isUITesting, isActive, let appliedPlan {
            UNUserNotificationCenter.current().add(
                UNNotificationRequest(identifier: identifiers[0], content: content(for: appliedPlan), trigger: nil)
            )
        }
    }

    private static func content(for plan: ReviewReminderPlan) -> UNNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = plan.title
        content.body = "Your Apple Pay payments are waiting to be logged or dismissed."
        content.sound = .default
        content.userInfo = ["type": routeType]
        return content
    }

    /// The latest scheduled time that has passed is when the last nudge went out.
    private static func recordFired(now: Date, in defaults: UserDefaults) -> Date? {
        let scheduled = defaults.array(forKey: scheduledKey) as? [Date] ?? []
        if let fired = scheduled.filter({ $0 <= now }).max() {
            defaults.set(fired, forKey: lastFiredKey)
        }
        return defaults.object(forKey: lastFiredKey) as? Date
    }
}
