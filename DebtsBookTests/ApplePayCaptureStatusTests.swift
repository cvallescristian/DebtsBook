import Testing
import Foundation
@testable import DebtsBook

struct ApplePayCaptureStatusTests {

    private let now = Date()

    private func defaults() -> UserDefaults {
        let name = "ApplePayCaptureStatusTests.\(UUID().uuidString)"
        return UserDefaults(suiteName: name)!
    }

    @Test func noCaptureIsNotSetUp() {
        #expect(ApplePayCaptureStatus().state(now: now) == .notSetUp)
        #expect(ApplePayCaptureStatus().settingsCaption(now: now) == "Not set up yet")
    }

    @Test func recentCaptureIsWorking() {
        let status = ApplePayCaptureStatus(lastDate: now.addingTimeInterval(-2 * 60 * 60), lastMerchant: "Countdown")
        #expect(status.state(now: now) == .working)
    }

    @Test func fourteenDaysIsStillWorkingThenQuiet() {
        let day: TimeInterval = 24 * 60 * 60
        #expect(ApplePayCaptureStatus(lastDate: now.addingTimeInterval(-14 * day)).state(now: now) == .working)
        #expect(ApplePayCaptureStatus(lastDate: now.addingTimeInterval(-15 * day)).state(now: now) == .quiet)
    }

    @Test func recordsAndLoadsTheLastCapture() {
        let store = defaults()
        let when = now.addingTimeInterval(-60)
        ApplePayCaptureStatus.recordCapture(merchant: "Countdown", at: when, in: store)
        let status = ApplePayCaptureStatus.load(from: store)
        #expect(status.lastMerchant == "Countdown")
        #expect(status.lastDate == when)
    }

    @Test func aProblemWinsInTheSettingsCaption() {
        let status = ApplePayCaptureStatus(lastDate: now, lastMerchant: "Apple Pay", problem: .merchantMissing)
        #expect(status.settingsCaption(now: now) == "Needs a quick fix")
    }

    @Test func resetClearsEverything() {
        let store = defaults()
        ApplePayCaptureStatus.recordCapture(merchant: "Countdown", in: store)
        ApplePayCaptureStatus.recordProblem(.merchantMissing, in: store)
        store.set(true, forKey: ApplePayCaptureStatus.firstCaptureSeenKey)
        ApplePayCaptureStatus.reset(in: store)
        #expect(ApplePayCaptureStatus.load(from: store) == ApplePayCaptureStatus())
        #expect(!store.bool(forKey: ApplePayCaptureStatus.firstCaptureSeenKey))
    }
}
