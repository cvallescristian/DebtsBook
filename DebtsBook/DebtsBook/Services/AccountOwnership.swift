import Foundation
import SwiftData

/// The local store belongs to one Supabase account at a time. Syncing a store that belongs to a
/// different account is destructive: pulls for the old account's connections come back empty
/// (RLS) and the reconcile pass deletes every shared expense locally. So nothing syncs until the
/// signed-in account is confirmed as the owner.
enum AccountOwnership {
    static let ownerKey = "dataOwnerUserID"

    enum Decision: Equatable {
        case adopt
        case proceed
        case askToSwitch
    }

    static var owner: String? {
        get { UserDefaults.standard.string(forKey: ownerKey) }
        set { UserDefaults.standard.set(newValue, forKey: ownerKey) }
    }

    static func decide(owner: String?, signedIn: String, hasLocalData: Bool) -> Decision {
        if owner == signedIn {
            return .proceed
        }
        if owner == nil || !hasLocalData {
            return .adopt
        }
        return .askToSwitch
    }

    /// Changes the old account never got on the server. Erasing loses them for good.
    static func unsyncedWarning(pendingChanges: Int) -> String? {
        if pendingChanges <= 0 {
            return nil
        }
        if pendingChanges == 1 {
            return "1 change on this iPhone hasn't been backed up to your other account. Erasing loses it."
        }
        return "\(pendingChanges) changes on this iPhone haven't been backed up to your other account. Erasing loses them."
    }

    static func eraseConfirmationMessage(pendingChanges: Int) -> String {
        if pendingChanges <= 0 {
            return "This can't be undone. Export a backup first if you want to keep a copy."
        }
        let changes = pendingChanges == 1 ? "1 change that isn't backed up" : "\(pendingChanges) changes that aren't backed up"
        return "This can't be undone and erases \(changes). Export a backup first, or cancel, sign in to your other account and let it sync."
    }

    static func hasLocalData(in context: ModelContext) -> Bool {
        AppModelContainer.modelTypes.contains { type in
            count(of: type, in: context) > 0
        }
    }

    /// Local only: the old account's server data stays intact, and the new account must not
    /// touch it (unlike Reset App, which disconnects friends on the server).
    /// No explicit save: saving here re-renders visible rows synchronously while they still
    /// hold the deleted models, which crashes on the first property read. Autosave commits
    /// after @Query has dropped them.
    static func eraseLocalData(in context: ModelContext) {
        for type in AppModelContainer.modelTypes {
            deleteAll(type, in: context)
        }
    }

    /// Signing out keeps your own expenses, budgets and settings but removes friends, their
    /// expenses and activity from this iPhone. They stay on the server (no tombstones) and come
    /// back on the next sign-in, whose pulls start from scratch.
    static func removeFriendData(in context: ModelContext, defaults: UserDefaults = .standard) {
        SyncChangeTracker.applyingSyncChanges(in: context) {
            let expenses = (try? context.fetch(FetchDescriptor<Expense>())) ?? []
            let activities = (try? context.fetch(FetchDescriptor<Activity>())) ?? []
            let friends = (try? context.fetch(FetchDescriptor<Friend>())) ?? []
            for expense in expenses where expense.friend != nil {
                context.delete(expense)
            }
            for activity in activities where activity.friend != nil {
                context.delete(activity)
            }
            for friend in friends {
                context.delete(friend)
            }
        }
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("syncCursor.") {
            defaults.removeObject(forKey: key)
        }
    }

    private static func count<T: PersistentModel>(of type: T.Type, in context: ModelContext) -> Int {
        (try? context.fetchCount(FetchDescriptor<T>())) ?? 0
    }

    private static func deleteAll<T: PersistentModel>(_ type: T.Type, in context: ModelContext) {
        let objects = (try? context.fetch(FetchDescriptor<T>())) ?? []
        for object in objects {
            context.delete(object)
        }
    }
}
