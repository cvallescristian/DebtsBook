import Testing
import Foundation
import SwiftData
@testable import DebtsBook

@MainActor
struct AccountOwnershipTests {

    @Test func firstSignInAdoptsTheDevice() {
        #expect(AccountOwnership.decide(owner: nil, signedIn: "a", hasLocalData: true) == .adopt)
    }

    @Test func sameAccountProceeds() {
        #expect(AccountOwnership.decide(owner: "a", signedIn: "a", hasLocalData: true) == .proceed)
    }

    @Test func differentAccountWithDataAsks() {
        #expect(AccountOwnership.decide(owner: "a", signedIn: "b", hasLocalData: true) == .askToSwitch)
    }

    @Test func differentAccountOnEmptyDeviceAdopts() {
        #expect(AccountOwnership.decide(owner: "a", signedIn: "b", hasLocalData: false) == .adopt)
    }

    @Test func eraseLeavesNoLocalData() {
        let context = TestModelContainer.shared.mainContext
        context.insert(Friend(name: "Sam"))
        context.insert(PendingExpense(merchant: "Countdown", amount: 10, cardName: nil))
        #expect(AccountOwnership.hasLocalData(in: context))

        AccountOwnership.eraseLocalData(in: context)

        #expect(!AccountOwnership.hasLocalData(in: context))
    }

    @Test func noWarningWhenEverythingIsBackedUp() {
        #expect(AccountOwnership.unsyncedWarning(pendingChanges: 0) == nil)
        #expect(!AccountOwnership.eraseConfirmationMessage(pendingChanges: 0).contains("aren't backed up"))
    }

    @Test func warningStatesHowManyChangesWouldBeLost() {
        #expect(AccountOwnership.unsyncedWarning(pendingChanges: 1)?.hasPrefix("1 change ") == true)
        #expect(AccountOwnership.unsyncedWarning(pendingChanges: 3)?.hasPrefix("3 changes ") == true)
        #expect(AccountOwnership.eraseConfirmationMessage(pendingChanges: 3).contains("3 changes that aren't backed up"))
    }
}
