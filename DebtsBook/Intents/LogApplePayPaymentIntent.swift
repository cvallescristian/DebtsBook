import AppIntents
import SwiftData

/// Run by a Shortcuts "Transaction" automation after each Apple Pay payment.
/// Merchant and Amount are optional so a field left unlinked reaches `ApplePayCapture`, which
/// flags it on the Apple Pay Import screen, instead of Shortcuts stopping with an error.
struct LogApplePayPaymentIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Apple Pay Payment"
    static let description = IntentDescription("Adds a payment to DebtsBook's pending expenses so you can log it later.")
    static let openAppWhenRun = false

    @Parameter(title: "Merchant")
    var merchant: String?

    @Parameter(title: "Amount")
    var amount: String?

    @Parameter(title: "Card")
    var card: String?

    // Without a summary, iOS 26 Shortcuts shows the action as a closed card with no fields to link.
    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$amount) at \(\.$merchant)") {
            \.$card
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        await PaymentNotification.captureAndNotify(merchant: merchant, amount: amount, card: card, context: AppModelContainer.shared.mainContext)
        return .result()
    }
}

struct DebtsBookShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: LogApplePayPaymentIntent(),
            phrases: ["Log a payment in \(.applicationName)"],
            shortTitle: "Log Apple Pay Payment",
            systemImageName: "creditcard"
        )
    }
}
