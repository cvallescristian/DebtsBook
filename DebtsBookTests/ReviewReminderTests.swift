import Testing
import Foundation
@testable import DebtsBook

@MainActor
struct ReviewReminderTests {

    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Pacific/Auckland")!
        return calendar
    }()

    private func date(_ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 6, day: day, hour: hour))!
    }

    private func plan(_ pending: [Date], lastFired: Date? = nil, now: Date) -> ReviewReminderPlan? {
        ReviewReminderPlan.make(pendingDates: pending, lastFired: lastFired, now: now, calendar: calendar)
    }

    @Test func nothingPendingMeansNoReminder() {
        #expect(plan([], now: date(1)) == nil)
    }

    @Test func firstReminderIsTheEveningAfterThreeDaysThenWeekly() {
        let plan = plan([date(1)], now: date(1))
        #expect(plan?.dates == [date(4, 18), date(11, 18), date(18, 18), date(25, 18)])
    }

    @Test func aPaymentPaidLateInTheDayWaitsForTheNextEvening() {
        #expect(plan([date(1, 20)], now: date(1, 21))?.dates.first == date(5, 18))
    }

    @Test func theOldestPaymentDecidesAndAllAreCounted() {
        let plan = plan([date(5), date(1), date(3)], now: date(5, 13))
        #expect(plan?.count == 3)
        #expect(plan?.dates.first == date(5, 18))
    }

    @Test func neverMoreThanOneAWeek() {
        // Reminded on the 4th, opened the app on the 5th without reviewing.
        #expect(plan([date(1)], lastFired: date(4, 18), now: date(5))?.dates.first == date(11, 18))
        // A newer payment is now the oldest one: still a week after the last reminder.
        #expect(plan([date(2)], lastFired: date(4, 18), now: date(6))?.dates.first == date(11, 18))
    }

    @Test func neverSchedulesInThePast() {
        #expect(plan([date(1)], now: date(20, 18))?.dates.first == date(21, 18))
    }

    @Test func titleCountsPayments() {
        #expect(ReviewReminderPlan(count: 1, dates: []).title == "1 payment to review")
        #expect(ReviewReminderPlan(count: 4, dates: []).title == "4 payments to review")
    }

    @Test func respectsTheNotificationSettings() {
        let name = "ReviewReminderTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(!ReviewReminder.isEnabled(in: defaults))
        defaults.set(true, forKey: NotificationService.enabledKey)
        #expect(ReviewReminder.isEnabled(in: defaults))
        defaults.set(false, forKey: NotificationService.pendingReviewKey)
        #expect(!ReviewReminder.isEnabled(in: defaults))
    }

    @Test func tappingTheReminderOpensTheReview() {
        #expect(NotificationRoute(userInfo: ["type": ReviewReminder.routeType]) == .pendingReview)
    }

    @Test func signedOutSummaryCountsOnlyThePaymentReminder() {
        let name = "ReviewReminderTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(false, forKey: NotificationService.paidKey)
        #expect(NotificationSummary.text(enabled: true, signedIn: false, defaults: defaults) == "On")
        defaults.set(false, forKey: NotificationService.pendingReviewKey)
        #expect(NotificationSummary.text(enabled: true, signedIn: false, defaults: defaults) == "Off")
        defaults.set(true, forKey: NotificationService.eachPaymentKey)
        #expect(NotificationSummary.text(enabled: true, signedIn: false, defaults: defaults) == "1 of 2 on")
    }
}
