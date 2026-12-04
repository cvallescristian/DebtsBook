import Foundation
import SwiftData

/// The one door for user actions that change data. Every insert, delete or edit a screen
/// makes goes through here, which schedules a sync; the sync saves first (so
/// SyncChangeTracker logs the change as dirty or as a tombstone) and then uploads.
///
/// Saving is left to the sync a moment later on purpose: saving right after a delete
/// re-renders rows that still hold the deleted model and crashes on the first read.
///
/// CI (scripts/check-data-store.sh) fails if a view calls modelContext.insert/delete directly.
@MainActor
enum DataStore {

    static func insert(_ model: some PersistentModel, into context: ModelContext) {
        context.insert(model)
        commit(context)
    }

    static func delete(_ model: some PersistentModel, from context: ModelContext) {
        context.delete(model)
        // Save now so delete rules (nullify) apply at once; until then, related rows still point at
        // the deleted model and reading it traps. The save hook records the tombstone and schedules sync.
        try? context.save()
        commit(context)
    }

    /// Deletes many models and saves once: one redraw instead of one per row (Reset App, Delete All).
    static func deleteAll(_ models: [some PersistentModel], from context: ModelContext) {
        guard !models.isEmpty else { return }
        for model in models {
            context.delete(model)
        }
        try? context.save()
        commit(context)
    }

    /// Ends an action that only edited properties of existing models.
    static func commit(_ context: ModelContext) {
        SyncChangeTracker.markPendingChanges(in: context)
        SyncCoordinator.scheduleSync(in: context)
    }
}
