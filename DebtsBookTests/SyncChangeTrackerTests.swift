import Testing
import Foundation
import SwiftData
@testable import DebtsBook

@MainActor
struct SyncChangeTrackerTests {

    private func makeContext() throws -> ModelContext {
        let context = TestModelContainer.shared.mainContext
        SyncChangeTracker.start(observing: context)
        AccountOwnership.eraseLocalData(in: context)
        try context.save()
        return context
    }

    private func tombstones(in context: ModelContext) throws -> [SyncTombstone] {
        try context.fetch(FetchDescriptor<SyncTombstone>())
    }

    @Test func savingNewRowsMarksThemDirtyWithARemoteID() throws {
        let context = try makeContext()
        let group = ExpenseGroup(name: "Food")
        let lunch = Expense(title: "Lunch", amount: 12, group: group)
        context.insert(group)
        context.insert(lunch)
        try context.save()

        #expect(group.isDirty && group.remoteID != nil)
        #expect(lunch.isDirty && lunch.remoteID != nil)
        #expect(lunch.syncTable == "personal_expenses")
    }

    @Test func editingASyncedRowMarksItDirtyAgain() throws {
        let context = try makeContext()
        let budget = Budget(amount: 100, period: .week)
        context.insert(budget)
        try context.save()
        SyncChangeTracker.applyingSyncChanges(in: context) { budget.isDirty = false }

        budget.amount = 150
        try context.save()

        #expect(budget.isDirty)
    }

    @Test func syncWritesDoNotCountAsLocalEdits() throws {
        let context = try makeContext()
        let friend = Friend(name: "Sam")
        SyncChangeTracker.applyingSyncChanges(in: context) { context.insert(friend) }

        #expect(!friend.isDirty)
    }

    @Test func deletingASyncedRowLeavesATombstone() throws {
        let context = try makeContext()
        let friend = Friend(name: "Sam")
        context.insert(friend)
        try context.save()
        let remoteID = try #require(friend.remoteID)

        context.delete(friend)
        try context.save()

        let saved = try tombstones(in: context)
        #expect(saved.count == 1)
        #expect(saved.first?.table == "friends")
        #expect(saved.first?.remoteID == remoteID)
    }

    @Test func deletingANeverSyncedRowLeavesNoTombstone() throws {
        let context = try makeContext()
        let friend = Friend(name: "Sam")
        SyncChangeTracker.applyingSyncChanges(in: context) { context.insert(friend) }

        context.delete(friend)
        try context.save()

        #expect(try tombstones(in: context).isEmpty)
    }

    @Test func linkedFriendRowsKeepTheirIDsForTheSharedServices() throws {
        let context = try makeContext()
        let friend = Friend(name: "Sam")
        friend.linkedUserID = UUID()
        let dinner = Expense(title: "Dinner", amount: 30, friend: friend)
        context.insert(friend)
        context.insert(dinner)
        try context.save()

        #expect(dinner.syncTable == "expenses")
        #expect(!dinner.isDirty && dinner.remoteID == nil)
        #expect(!dinner.isSynced)

        dinner.remoteID = UUID()
        #expect(dinner.isSynced)
    }

    @Test func dataStoreMarksEditsWaitingBeforeAnySave() throws {
        let context = try makeContext()
        let lunch = Expense(title: "Lunch", amount: 12)
        context.insert(lunch)
        try context.save()
        SyncChangeTracker.applyingSyncChanges(in: context) { lunch.isDirty = false }
        #expect(lunch.isSynced)

        lunch.amount = 15
        DataStore.commit(context)

        #expect(lunch.isDirty)
        #expect(!lunch.isSynced)
    }

    @Test func deleteAllRemovesEveryRowWithOneSave() throws {
        let context = try makeContext()
        let lunch = Expense(title: "Lunch", amount: 12)
        let taxi = Expense(title: "Taxi", amount: 20)
        context.insert(lunch)
        context.insert(taxi)
        try context.save()
        let ids = try [#require(lunch.remoteID), #require(taxi.remoteID)]

        DataStore.deleteAll([lunch, taxi], from: context)

        #expect(try context.fetch(FetchDescriptor<Expense>()).isEmpty)
        // Other tests' tombstones share the in-memory store, so look for these two only.
        let saved = Set(try tombstones(in: context).map(\.remoteID))
        #expect(ids.allSatisfy(saved.contains))
    }

    @Test func signingOutRemovesOnlyFriendDataWithoutTombstones() throws {
        let context = try makeContext()
        let friend = Friend(name: "Sam")
        let dinner = Expense(title: "Dinner", amount: 30, friend: friend)
        let lunch = Expense(title: "Lunch", amount: 12)
        context.insert(friend)
        context.insert(dinner)
        context.insert(lunch)
        try context.save()
        let friendID = try #require(friend.remoteID)
        let defaults = try #require(UserDefaults(suiteName: "signOutTest"))
        defaults.set(Date(), forKey: "syncCursor.owner.personal_expenses")

        AccountOwnership.removeFriendData(in: context, defaults: defaults)

        #expect(try context.fetch(FetchDescriptor<Friend>()).isEmpty)
        #expect(try context.fetch(FetchDescriptor<Expense>()).map(\.title) == ["Lunch"])
        // Still on the server: nothing may be queued for deletion there.
        #expect(!(try tombstones(in: context).contains { $0.remoteID == friendID }))
        #expect(defaults.object(forKey: "syncCursor.owner.personal_expenses") == nil)
    }

    @Test func ownerRowIsSyncedOnlyWithoutUnpushedEdits() throws {
        let context = try makeContext()
        let lunch = Expense(title: "Lunch", amount: 12)
        context.insert(lunch)
        try context.save()
        #expect(!lunch.isSynced)

        SyncChangeTracker.applyingSyncChanges(in: context) { lunch.isDirty = false }
        #expect(lunch.isSynced)
    }
}
