import Foundation
import UIKit
import UserNotifications
import SwiftData
import Supabase

private struct DeviceTokenUpsert: Encodable {
    let token: String
    let user_id: UUID
    let env: String
    let notify_expense_changes: Bool
    let notify_paid: Bool
    let notify_settled_up: Bool
    let notify_friend_requests: Bool
    let notify_reminders: Bool
    let notify_budgets: Bool
}

private struct DevicePreferencesUpdate: Encodable {
    let notify_expense_changes: Bool
    let notify_paid: Bool
    let notify_settled_up: Bool
    let notify_friend_requests: Bool
    let notify_reminders: Bool
    let notify_budgets: Bool
}

/// Push notifications are sent server-side (supabase/functions/notify-activity) to every
/// token in `device_tokens`; this only manages permission and keeps this device's row current.
final class NotificationService: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationService()

    static let enabledKey = "notifyFriendChanges"
    static let expenseChangesKey = "notifyExpenseChanges"
    static let paidKey = "notifyPaid"
    static let settledUpKey = "notifySettledUp"
    static let friendRequestsKey = "notifyFriendRequests"
    static let remindersKey = "notifyReminders"
    static let budgetsKey = "notifyBudgets"
    /// ReviewReminder is scheduled on this device, so this switch has no server column.
    static let pendingReviewKey = "notifyPendingReview"
    /// PaymentNotification, also device-only. The only switch that starts off.
    static let eachPaymentKey = "notifyEachPayment"
    private static let tokenKey = "apnsDeviceToken"

    private let client = SupabaseManager.shared.client

    #if DEBUG
    private let apnsEnvironment = "sandbox"
    #else
    private let apnsEnvironment = "production"
    #endif

    private override init() {
        super.init()
        UNUserNotificationCenter.current().delegate = self
    }

    // Without this iOS drops the banner while the app is in the foreground.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    // Not the async variant: its completion handler reaches UIKit off the main thread, which
    // aborts the app on every tap.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        nonisolated(unsafe) let userInfo = response.notification.request.content.userInfo
        let route = NotificationRoute(userInfo: userInfo)
        let actionID = response.actionIdentifier
        nonisolated(unsafe) let done = completionHandler
        DispatchQueue.main.async {
            // A button on a payment's notification: act without opening the app.
            if let action = PaymentNotification.Action(rawValue: actionID) {
                Task { @MainActor in
                    await PaymentNotification.handle(action, userInfo: userInfo, context: AppModelContainer.shared.mainContext)
                    done()
                }
                return
            }
            NotificationRouter.shared.pendingRoute = route
            done()
        }
    }

    func enable() async -> Bool {
        let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
        if granted {
            UIApplication.shared.registerForRemoteNotifications()
        }
        return granted
    }

    func disable() async {
        await removeDeviceToken()
    }

    /// APNs tokens can change between launches, so re-register whenever a session starts.
    func registerIfEnabled() {
        guard UserDefaults.standard.bool(forKey: Self.enabledKey) else { return }
        UIApplication.shared.registerForRemoteNotifications()
    }

    func save(deviceToken: Data) async {
        let token = Self.hexString(from: deviceToken)
        UserDefaults.standard.set(token, forKey: Self.tokenKey)
        guard UserDefaults.standard.bool(forKey: Self.enabledKey),
              let userID = AuthService.shared.syncUserID else { return }
        let preferences = Self.preferences
        let upsert = DeviceTokenUpsert(
            token: token,
            user_id: userID,
            env: apnsEnvironment,
            notify_expense_changes: preferences.notify_expense_changes,
            notify_paid: preferences.notify_paid,
            notify_settled_up: preferences.notify_settled_up,
            notify_friend_requests: preferences.notify_friend_requests,
            notify_reminders: preferences.notify_reminders,
            notify_budgets: preferences.notify_budgets
        )
        try? await client.from("device_tokens").upsert(upsert, onConflict: "token").execute()
    }

    /// Sends this device's per-type switches; the server skips pushes they turn off.
    func updatePreferences() async {
        guard UserDefaults.standard.bool(forKey: Self.enabledKey),
              let token = UserDefaults.standard.string(forKey: Self.tokenKey) else { return }
        try? await client.from("device_tokens").update(Self.preferences).eq("token", value: token).execute()
    }

    /// Each switch defaults to on, matching the server columns.
    static func isEnabled(_ key: String, in defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: key) as? Bool ?? true
    }

    private static var preferences: DevicePreferencesUpdate {
        DevicePreferencesUpdate(
            notify_expense_changes: isEnabled(expenseChangesKey),
            notify_paid: isEnabled(paidKey),
            notify_settled_up: isEnabled(settledUpKey),
            notify_friend_requests: isEnabled(friendRequestsKey),
            notify_reminders: isEnabled(remindersKey),
            notify_budgets: isEnabled(budgetsKey)
        )
    }

    /// APNs expects the token as lowercase hex in the request path.
    static func hexString(from deviceToken: Data) -> String {
        deviceToken.map { String(format: "%02x", $0) }.joined()
    }

    /// Must run before sign-out: RLS only lets the owning user delete the row.
    func removeDeviceToken() async {
        guard let token = UserDefaults.standard.string(forKey: Self.tokenKey) else { return }
        try? await client.from("device_tokens").delete().eq("token", value: token).execute()
    }
}
