import Foundation

/// Shops whose Apple Pay payments are logged without review, the way you usually log them there.
/// Device-only, like Personalization: kept in UserDefaults, not synced or backed up.
enum AutoLogRules {
    /// Normalized merchant name → the name as Wallet sent it, for Settings.
    static let trustedKey = "autoLog.trustedMerchants"
    /// Normalized merchant names you said "Not now" to, or stopped: never offered again.
    static let declinedKey = "autoLog.declinedMerchants"
    /// Logged this many times before we offer to do it automatically.
    static let offerAfter = 3

    static func trusted(_ defaults: UserDefaults = .standard) -> [String: String] {
        defaults.dictionary(forKey: trustedKey) as? [String: String] ?? [:]
    }

    static func isTrusted(_ merchant: String, defaults: UserDefaults = .standard) -> Bool {
        trusted(defaults)[ExpenseSuggestions.normalize(merchant)] != nil
    }

    static func trust(_ merchant: String, defaults: UserDefaults = .standard) {
        let key = ExpenseSuggestions.normalize(merchant)
        guard !key.isEmpty else { return }
        var rules = trusted(defaults)
        rules[key] = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        defaults.set(rules, forKey: trustedKey)
    }

    /// Stops auto-logging a shop, and doesn't offer it again.
    static func stopTrusting(_ merchant: String, defaults: UserDefaults = .standard) {
        var rules = trusted(defaults)
        rules[ExpenseSuggestions.normalize(merchant)] = nil
        defaults.set(rules, forKey: trustedKey)
        decline(merchant, defaults: defaults)
    }

    static func decline(_ merchant: String, defaults: UserDefaults = .standard) {
        let key = ExpenseSuggestions.normalize(merchant)
        guard !key.isEmpty else { return }
        let declined = Set(defaults.stringArray(forKey: declinedKey) ?? []).union([key])
        defaults.set(declined.sorted(), forKey: declinedKey)
    }

    static func isDeclined(_ merchant: String, defaults: UserDefaults = .standard) -> Bool {
        (defaults.stringArray(forKey: declinedKey) ?? []).contains(ExpenseSuggestions.normalize(merchant))
    }

    static func reset(_ defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: trustedKey)
        defaults.removeObject(forKey: declinedKey)
    }

    /// Offer auto-logging when the usual is a personal expense in a budget, used at least
    /// `offerAfter` times, and you haven't already said yes or no for this shop.
    /// Shared expenses are never logged automatically.
    static func shouldOffer(merchant: String, usual: ExpenseSuggestion?, defaults: UserDefaults = .standard) -> Bool {
        guard let usual, usual.group != nil, usual.friend == nil, usual.count >= offerAfter else { return false }
        return !isTrusted(merchant, defaults: defaults) && !isDeclined(merchant, defaults: defaults)
    }
}
