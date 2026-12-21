import Foundation
import SwiftData

/// What the Log Apple Pay Payment action does with a run. A half-linked automation still captures
/// what it can, and problems show on the Apple Pay Import screen instead of as a system error.
@MainActor
enum ApplePayCapture {
    static let unknownMerchant = "Apple Pay"

    /// Returns whether a new pending payment was added.
    @discardableResult
    static func log(
        merchant: String?,
        amount: String?,
        card: String?,
        at date: Date = Date(),
        defaults: UserDefaults = .standard,
        to context: ModelContext
    ) -> Bool {
        let amountText = trimmed(amount)
        guard !amountText.isEmpty else {
            // Wallet sometimes runs the automation an extra time with no amount, next to the real run.
            // While payments are arriving that means nothing; otherwise Amount probably isn't linked.
            let status = ApplePayCaptureStatus.load(from: defaults)
            if status.state(now: date) != .working && status.problem == nil {
                ApplePayCaptureStatus.recordProblem(.amountMissing, in: defaults)
            }
            return false
        }
        guard let value = PendingExpense.parseAmount(amountText) else {
            ApplePayCaptureStatus.recordProblem(.amountUnreadable, in: defaults)
            return false
        }
        // Card checks and some transit taps come through as 0: nothing to log, nothing wrong.
        guard value > 0 else { return false }

        let merchantName = trimmed(merchant)
        let name = merchantName.isEmpty ? unknownMerchant : merchantName
        ApplePayCaptureStatus.recordCapture(merchant: name, at: date, in: defaults)
        if merchantName.isEmpty {
            ApplePayCaptureStatus.recordProblem(.merchantMissing, in: defaults)
        }
        return PendingExpense.add(
            merchant: name,
            amount: value,
            cardName: card,
            date: date,
            currencyCode: PendingExpense.parseCurrency(amountText, home: AppCurrency.code),
            to: context
        )
    }

    private static func trimmed(_ text: String?) -> String {
        (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
