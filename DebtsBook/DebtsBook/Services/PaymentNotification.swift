import Foundation
import SwiftData
import UserNotifications

/// Optional notification after each captured Apple Pay payment ("Countdown, $54.20"), with buttons to
/// log it without opening the app. Off by default. Made on this device; nothing leaves it.
@MainActor
enum PaymentNotification {
    /// `type` in the notification's userInfo, read by NotificationRoute.
    nonisolated static let routeType = "payment"

    enum Action: String {
        case log = "payment.log"
        case split = "payment.split"
        case later = "payment.later"
    }

    /// What the notification offers, worded like the one-tap menu in To review.
    struct Offer: Equatable {
        /// "Log to Food": how you usually log this shop.
        let logTitle: String
        /// "Split with Alex": the friend you share with most. Nil without friends or an account.
        let splitTitle: String?
    }

    enum Result: Equatable {
        case logged
        /// Already logged or dismissed in the app: nothing to do.
        case notPending
        /// Can't be done as the button said (a deleted budget or friend, or signed out): still pending.
        case needsReview
    }

    /// Needs Allow Notifications as well as its own switch, which starts off.
    static func isEnabled(in defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: NotificationService.enabledKey) && defaults.bool(forKey: NotificationService.eachPaymentKey)
    }

    // MARK: - Offering

    /// Nil when there's no usual budget or friend for the shop, it can't be logged in one tap, or
    /// it's a trusted shop that gets logged automatically.
    static func offer(for pending: PendingExpense, expenses: [Expense], friends: [Friend], sharesWithFriends: Bool, defaults: UserDefaults = .standard) -> Offer? {
        guard !AutoLog.willLog(pending, expenses: expenses, defaults: defaults),
              let usual = ExpenseSuggestions.usual(for: pending.merchant, in: expenses),
              usual.group != nil || (usual.friend != nil && sharesWithFriends),
              ExpenseDraft(pending: pending, usual: usual).isValid else { return nil }
        var splitTitle: String?
        if sharesWithFriends {
            let counts = Dictionary(grouping: expenses.compactMap(\.friend), by: \.persistentModelID).mapValues(\.count)
            let closest = friends
                .filter { counts[$0.persistentModelID] != nil }
                .max { (counts[$0.persistentModelID] ?? 0) < (counts[$1.persistentModelID] ?? 0) }
            // "Log to Food with Alex" already covers the friend you usually share this shop with.
            if let closest, closest.persistentModelID != usual.friend?.persistentModelID {
                splitTitle = Self.splitTitle(closest)
            }
        }
        return Offer(logTitle: ExpenseInboxSections.usualTitle(usual), splitTitle: splitTitle)
    }

    private static func splitTitle(_ friend: Friend) -> String {
        "Split with \(friend.name)"
    }

    /// Called by the Shortcuts action once it has added the payment made at `date`.
    static func notify(paymentAt date: Date, context: ModelContext) async {
        guard isEnabled() else { return }
        await sessionRestored()
        guard let pending = fetch(PendingExpense.self, context).first(where: { $0.date == date }),
              let offer = offer(
                for: pending,
                expenses: fetch(Expense.self, context),
                friends: fetch(Friend.self, context),
                sharesWithFriends: ExpenseInboxSections.sharesWithFriends
              ) else { return }

        let content = UNMutableNotificationContent()
        content.title = "\(pending.merchant), \(pending.amount.formatted(.currency(code: pending.displayCurrencyCode)))"
        content.body = "\(offer.logTitle)? Hold for more choices, or tap to review it."
        content.sound = .default
        content.userInfo = userInfo(for: pending, offer: offer)
        content.categoryIdentifier = await registerCategory(for: offer)
        let request = UNNotificationRequest(identifier: "\(routeType).\(date.timeIntervalSinceReferenceDate)", content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }

    /// Button titles belong to a category, so each pair of titles gets its own. Categories no
    /// notification uses any more are dropped.
    private static func registerCategory(for offer: Offer) async -> String {
        let center = UNUserNotificationCenter.current()
        // With Face ID on, logging from the lock screen asks for it too.
        let options: UNNotificationActionOptions = UserDefaults.standard.bool(forKey: AppLock.requireFaceIDKey) ? [.authenticationRequired] : []
        var actions = [UNNotificationAction(identifier: Action.log.rawValue, title: offer.logTitle, options: options, icon: UNNotificationActionIcon(systemImageName: "checkmark.circle"))]
        if let splitTitle = offer.splitTitle {
            actions.append(UNNotificationAction(identifier: Action.split.rawValue, title: splitTitle, options: options, icon: UNNotificationActionIcon(systemImageName: "person.2")))
        }
        actions.append(UNNotificationAction(identifier: Action.later.rawValue, title: "Later", options: [], icon: UNNotificationActionIcon(systemImageName: "clock")))
        let identifier = [routeType, offer.logTitle, offer.splitTitle ?? "", options.isEmpty ? "" : "locked"].joined(separator: "|")
        let inUse = Set(await center.deliveredNotifications().map(\.request.content.categoryIdentifier))
        let kept = await center.notificationCategories().filter { inUse.contains($0.identifier) && $0.identifier != identifier }
        center.setNotificationCategories(kept.union([UNNotificationCategory(identifier: identifier, actions: actions, intentIdentifiers: [])]))
        return identifier
    }

    // MARK: - Acting

    /// Which payment the notification is about, and the titles its buttons had.
    static func userInfo(for pending: PendingExpense, offer: Offer) -> [String: Any] {
        var info: [String: Any] = [
            "type": routeType,
            "merchant": pending.merchant,
            "amount": NSDecimalNumber(decimal: pending.amount).doubleValue,
            "date": pending.date.timeIntervalSinceReferenceDate,
            "log": offer.logTitle,
        ]
        info["split"] = offer.splitTitle
        return info
    }

    static func pendingPayment(matching info: [AnyHashable: Any], in context: ModelContext) -> PendingExpense? {
        guard let merchant = info["merchant"] as? String, let amount = info["amount"] as? Double,
              let date = info["date"] as? Double else { return nil }
        return fetch(PendingExpense.self, context).first {
            $0.merchant == merchant
                && abs(NSDecimalNumber(decimal: $0.amount).doubleValue - amount) < 0.001
                && abs($0.date.timeIntervalSinceReferenceDate - date) < 0.001
        }
    }

    /// Does what the button said, or nothing: if your usual changed since, the payment stays pending.
    @discardableResult
    static func perform(_ action: Action, userInfo info: [AnyHashable: Any], sharesWithFriends: Bool, in context: ModelContext) -> Result {
        guard let pending = pendingPayment(matching: info, in: context) else { return .notPending }
        let expenses = fetch(Expense.self, context)
        let friends = fetch(Friend.self, context)
        let usual = ExpenseSuggestions.usual(for: pending.merchant, in: expenses)
        let draft: ExpenseDraft
        switch action {
        case .later:
            return .needsReview
        case .log:
            guard let usual, ExpenseInboxSections.usualTitle(usual) == info["log"] as? String else { return .needsReview }
            draft = ExpenseDraft(pending: pending, usual: usual)
        case .split:
            guard sharesWithFriends, let title = info["split"] as? String else { return .needsReview }
            // Two friends with the same name: open the app rather than guess.
            let matches = friends.filter { splitTitle($0) == title }
            guard matches.count == 1, let friend = matches.first else { return .needsReview }
            draft = ExpenseDraft(pending: pending)
            if let usual {
                draft.useUsualName(usual)
            }
            draft.splitEqually(with: friend.persistentModelID, budget: usual?.group?.persistentModelID, label: usual?.label?.persistentModelID)
        }
        guard draft.isValid,
              let expense = saveNewExpense(from: draft, friends: friends, groups: fetch(ExpenseGroup.self, context), replacing: pending, in: context)
        else { return .needsReview }
        keepForUpload(expense, in: context)
        return .logged
    }

    /// With the app closed the account isn't confirmed yet, so the upload to a connected friend is
    /// skipped. Marked like a failed one, it's retried when the app opens; unmarked, the next pull
    /// would take it for an expense the friend deleted.
    private static func keepForUpload(_ expense: Expense, in context: ModelContext) {
        guard expense.friend?.linkedUserID != nil, AuthService.shared.syncUserID == nil else { return }
        expense.needsSharedPush = true
        for activity in fetch(Activity.self, context) where activity.expense?.persistentModelID == expense.persistentModelID {
            activity.needsSharedPush = true
        }
        try? context.save()
    }

    /// A button on the notification, usually with the app in the background or not running.
    static func handle(_ action: Action, userInfo info: [AnyHashable: Any], context: ModelContext) async {
        guard action != .later else { return }
        await sessionRestored()
        let result = perform(action, userInfo: info, sharesWithFriends: ExpenseInboxSections.sharesWithFriends, in: context)
        switch result {
        case .logged:
            // Uploads now if the account is ready; otherwise the next time the app opens.
            await SyncCoordinator.syncAll(into: context)
        case .notPending:
            break
        case .needsReview:
            let content = UNMutableNotificationContent()
            content.title = "\(info["merchant"] as? String ?? "Payment") wasn't logged"
            content.body = "Tap to review it in DebtsBook."
            content.userInfo = ["type": ReviewReminder.routeType]
            try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "\(routeType).needsReview", content: content, trigger: nil))
        }
    }

    /// Clears notifications about payments that were logged or dismissed in the app.
    static func removeOutdated(context: ModelContext) async {
        guard !TestModelContainer.isRunningTests else { return }
        let center = UNUserNotificationCenter.current()
        let outdated = await center.deliveredNotifications().filter {
            let info = $0.request.content.userInfo
            return info["type"] as? String == routeType && pendingPayment(matching: info, in: context) == nil
        }
        guard !outdated.isEmpty else { return }
        center.removeDeliveredNotifications(withIdentifiers: outdated.map(\.request.identifier))
    }

    /// Called when the app goes to the background.
    static func appDidEnterBackground(context: ModelContext) async {
        await removeOutdated(context: context)
        // UI tests can't pay with Apple Pay: leaving the app runs the Shortcuts action's steps once.
        if TestModelContainer.isUITesting, ProcessInfo.processInfo.arguments.contains("-paymentNotifications"), !didSimulatePayment {
            didSimulatePayment = true
            await captureAndNotify(merchant: "Countdown", amount: "$54.20", card: "Visa", context: context)
        }
    }

    private static var didSimulatePayment = false

    /// What the Shortcuts action does with a payment.
    static func captureAndNotify(merchant: String?, amount: String?, card: String?, context: ModelContext) async {
        let date = Date()
        guard ApplePayCapture.log(merchant: merchant, amount: amount, card: card, at: date, to: context) else { return }
        await notify(paymentAt: date, context: context)
    }

    // MARK: - Helpers

    private static func fetch<T: PersistentModel>(_ type: T.Type, _ context: ModelContext) -> [T] {
        (try? context.fetch(FetchDescriptor<T>())) ?? []
    }

    /// A background launch starts with the session still being restored from the keychain, and
    /// friends only count when signed in.
    private static func sessionRestored() async {
        for _ in 0..<20 where AuthService.shared.isRestoringSession {
            try? await Task.sleep(for: .milliseconds(250))
        }
    }
}
