import Foundation

/// Whether the Shortcuts automation is delivering Apple Pay payments, from the last one it captured.
/// Device-only (`UserDefaults`), like the pending payments themselves.
struct ApplePayCaptureStatus: Equatable {
    static let lastDateKey = "applePay.lastCaptureDate"
    static let lastMerchantKey = "applePay.lastCaptureMerchant"
    /// Set once the person has seen (and closed) the "It works!" note for their first capture.
    static let firstCaptureSeenKey = "applePay.firstCaptureSeen"
    static let problemKey = "applePay.setupProblem"
    /// No capture for this long and the screen suggests checking the automation.
    static let quietAfter: TimeInterval = 14 * 24 * 60 * 60

    enum State: Equatable {
        case notSetUp
        case working
        case quiet
    }

    /// Something the last runs of the automation showed is wrong with its setup.
    enum Problem: String {
        case amountMissing
        case amountUnreadable
        case merchantMissing
    }

    var lastDate: Date?
    var lastMerchant: String?
    var problem: Problem?

    func state(now: Date = Date()) -> State {
        guard let lastDate else { return .notSetUp }
        return now.timeIntervalSince(lastDate) > Self.quietAfter ? .quiet : .working
    }

    static func load(from defaults: UserDefaults = .standard) -> ApplePayCaptureStatus {
        ApplePayCaptureStatus(
            lastDate: defaults.object(forKey: lastDateKey) as? Date,
            lastMerchant: defaults.string(forKey: lastMerchantKey),
            problem: defaults.string(forKey: problemKey).flatMap(Problem.init)
        )
    }

    /// Called by the Shortcuts action for every payment it reads, duplicates included: the automation ran.
    /// Clears any earlier problem, since the payment came through.
    static func recordCapture(merchant: String, at date: Date = Date(), in defaults: UserDefaults = .standard) {
        defaults.set(date, forKey: lastDateKey)
        defaults.set(merchant, forKey: lastMerchantKey)
        defaults.removeObject(forKey: problemKey)
    }

    static func recordProblem(_ problem: Problem, in defaults: UserDefaults = .standard) {
        defaults.set(problem.rawValue, forKey: problemKey)
    }

    static func reset(in defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: lastDateKey)
        defaults.removeObject(forKey: lastMerchantKey)
        defaults.removeObject(forKey: firstCaptureSeenKey)
        defaults.removeObject(forKey: problemKey)
    }

    /// The short line under Apple Pay Import in Settings.
    func settingsCaption(now: Date = Date()) -> String {
        if problem != nil { return "Needs a quick fix" }
        return switch state(now: now) {
        case .notSetUp: "Not set up yet"
        case .working: "Working"
        case .quiet: "No payments lately"
        }
    }
}
