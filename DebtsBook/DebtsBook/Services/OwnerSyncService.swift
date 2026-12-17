import Foundation
import SwiftData
import Supabase
import OSLog

// Syncs everything that isn't shared through a connection (friends, groups, budgets, and
// expenses/activity that are personal or with a not-yet-linked friend) to the owner-only
// tables from migrations 0010/0011, using dirty flags, tombstones and a pull-since cursor.
//
// The connection-shared `expenses`/`activities` stay on ExpenseSyncService/ActivitySyncService
// (hard deletes + reconcile) until builds that don't understand `deleted_at` are gone: an
// older build would keep showing a soft-deleted shared expense forever.

/// The server side of owner sync. SupabaseSyncBackend in the app, a fake in tests.
protocol SyncBackend {
    func upsert<Row: Encodable>(_ rows: [Row], into table: String) async throws
    func markDeleted(_ ids: [UUID], in table: String) async throws
    /// Removes rows from a connection-shared table (expenses, activities), which still use hard deletes.
    func hardDelete(_ ids: [UUID], in table: String) async throws
    /// Rows changed after `since` (all rows when nil), tombstones included.
    func fetchChanged<Row: Decodable>(_ table: String, since: Date?) async throws -> [Row]
}

struct SupabaseSyncBackend: SyncBackend {
    private var client: SupabaseClient { SupabaseManager.shared.client }

    private struct DeletedAt: Encodable {
        let deleted_at: Date
    }

    func upsert<Row: Encodable>(_ rows: [Row], into table: String) async throws {
        guard !rows.isEmpty else { return }
        try await client.from(table).upsert(rows).execute()
    }

    func markDeleted(_ ids: [UUID], in table: String) async throws {
        guard !ids.isEmpty else { return }
        try await client.from(table)
            .update(DeletedAt(deleted_at: Date()))
            .in("id", values: ids.map(\.uuidString))
            .execute()
    }

    func hardDelete(_ ids: [UUID], in table: String) async throws {
        guard !ids.isEmpty else { return }
        try await client.from(table)
            .delete()
            .in("id", values: ids.map(\.uuidString))
            .execute()
    }

    /// Full date and time with milliseconds, e.g. 2026-11-05T09:59:00.000Z (Postgres rejects
    /// a time on its own).
    static func timestamp(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    func fetchChanged<Row: Decodable>(_ table: String, since: Date?) async throws -> [Row] {
        var query = client.from(table).select()
        if let since {
            query = query.gt("updated_at", value: Self.timestamp(since))
        }
        return try await query.order("updated_at").execute().value
    }
}

// MARK: - Rows

/// Every owner row decodes these; `updated_at` is the cursor, `deleted_at` the tombstone.
protocol OwnerRow: Decodable {
    var id: UUID { get }
    var updated_at: Date? { get }
    var deleted_at: Date? { get }
}

/// Nullable columns are encoded as explicit nulls, so clearing a field (e.g. removing an
/// expense's group) reaches the server instead of being skipped by encodeIfPresent.
private extension KeyedEncodingContainer {
    mutating func encodeNullable<T: Encodable>(_ value: T?, forKey key: Key) throws {
        if let value {
            try encode(value, forKey: key)
        } else {
            try encodeNil(forKey: key)
        }
    }
}

/// No connection_id or linked_user_id: links are owned by ConnectService and the invite RPC.
/// A stale local link (e.g. data from before an update or another environment) would
/// otherwise fail the friends foreign key and block the upload.
struct SyncFriendRow: Encodable {
    let id: UUID
    let owner_id: UUID
    let name: String
    let icon_name: String?

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(owner_id, forKey: .owner_id)
        try c.encode(name, forKey: .name)
        try c.encodeNullable(icon_name, forKey: .icon_name)
    }

    private enum CodingKeys: String, CodingKey {
        case id, owner_id, name, icon_name
    }
}

struct GroupRow: Codable, OwnerRow {
    let id: UUID
    var owner_id: UUID?
    let name: String
    var icon_name: String?
    var color_name: String?
    /// Fixed budgets (migration 0025). Decoded as nil from a project without the columns.
    var fixed_limit: Decimal?
    var fixed_start: Date?
    /// Migration 0026.
    var currency_code: String?
    var fee_percent: Decimal?
    var updated_at: Date?
    var deleted_at: Date?

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encodeNullable(owner_id, forKey: .owner_id)
        try c.encode(name, forKey: .name)
        try c.encodeNullable(icon_name, forKey: .icon_name)
        try c.encodeNullable(color_name, forKey: .color_name)
        try c.encodeNullable(fixed_limit, forKey: .fixed_limit)
        try c.encodeNullable(fixed_start, forKey: .fixed_start)
        try c.encodeNullable(currency_code, forKey: .currency_code)
        try c.encodeNullable(fee_percent, forKey: .fee_percent)
    }
}

/// A label inside one budget (migration 0027).
struct LabelRow: Codable, OwnerRow {
    let id: UUID
    var owner_id: UUID?
    let group_id: UUID
    let name: String
    var color_name: String?
    var sort_order: Int?
    var updated_at: Date?
    var deleted_at: Date?

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encodeNullable(owner_id, forKey: .owner_id)
        try c.encode(group_id, forKey: .group_id)
        try c.encode(name, forKey: .name)
        try c.encodeNullable(color_name, forKey: .color_name)
        try c.encode(sort_order ?? 0, forKey: .sort_order)
    }
}

struct BudgetRow: Codable, OwnerRow {
    let id: UUID
    var owner_id: UUID?
    let group_id: UUID?
    let amount: Decimal
    let period: String
    var updated_at: Date?
    var deleted_at: Date?

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encodeNullable(owner_id, forKey: .owner_id)
        try c.encodeNullable(group_id, forKey: .group_id)
        try c.encode(amount, forKey: .amount)
        try c.encode(period, forKey: .period)
    }
}

struct PersonalExpenseRow: Codable, OwnerRow {
    let id: UUID
    var owner_id: UUID?
    let group_id: UUID?
    let friend_id: UUID?
    let title: String
    let amount: Decimal
    let comment: String?
    let date: Date
    let paid_by_me: Bool
    let split_type: String
    /// Only for custom splits; nil keeps older rows and projects without the column (0016) working on pull.
    var owed_amount: Decimal?
    let is_settled: Bool
    /// Paid in another currency (migration 0026).
    var foreign_amount: Decimal?
    var foreign_currency: String?
    var exchange_rate: Decimal?
    var fee_percent: Decimal?
    /// Migration 0027.
    var label_id: UUID?
    var updated_at: Date?
    var deleted_at: Date?

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encodeNullable(owner_id, forKey: .owner_id)
        try c.encodeNullable(group_id, forKey: .group_id)
        try c.encodeNullable(label_id, forKey: .label_id)
        try c.encodeNullable(friend_id, forKey: .friend_id)
        try c.encode(title, forKey: .title)
        try c.encode(amount, forKey: .amount)
        try c.encodeNullable(comment, forKey: .comment)
        try c.encode(date, forKey: .date)
        try c.encode(paid_by_me, forKey: .paid_by_me)
        try c.encode(split_type, forKey: .split_type)
        if let owed_amount {
            try c.encode(owed_amount, forKey: .owed_amount)
        }
        try c.encode(is_settled, forKey: .is_settled)
        try c.encodeNullable(foreign_amount, forKey: .foreign_amount)
        try c.encodeNullable(foreign_currency, forKey: .foreign_currency)
        try c.encodeNullable(exchange_rate, forKey: .exchange_rate)
        try c.encodeNullable(fee_percent, forKey: .fee_percent)
    }
}

struct PersonalActivityRow: Codable, OwnerRow {
    let id: UUID
    var owner_id: UUID?
    let friend_id: UUID?
    let friend_name: String?
    let type: String
    let expense_title: String
    let amount: Decimal
    let paid_by_me: Bool
    let date: Date
    var updated_at: Date?
    var deleted_at: Date?

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encodeNullable(owner_id, forKey: .owner_id)
        try c.encodeNullable(friend_id, forKey: .friend_id)
        try c.encodeNullable(friend_name, forKey: .friend_name)
        try c.encode(type, forKey: .type)
        try c.encode(expense_title, forKey: .expense_title)
        try c.encode(amount, forKey: .amount)
        try c.encode(paid_by_me, forKey: .paid_by_me)
        try c.encode(date, forKey: .date)
    }
}

/// Your group for a connection-shared expense (migration 0015), one row per owner and
/// expense. The expense row itself stays with ExpenseSyncService.
struct SharedExpenseGroupRow: Codable {
    var owner_id: UUID?
    let expense_id: UUID
    let group_id: UUID?
    /// Your label for it (migration 0027).
    var label_id: UUID?

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeNullable(owner_id, forKey: .owner_id)
        try c.encode(expense_id, forKey: .expense_id)
        try c.encodeNullable(group_id, forKey: .group_id)
        try c.encodeNullable(label_id, forKey: .label_id)
    }
}

// MARK: - Engine

@MainActor
struct OwnerSyncService {
    let backend: SyncBackend
    let context: ModelContext
    let ownerID: UUID
    var defaults: UserDefaults = .standard

    /// Pulls re-read this much before the cursor: a row committed slightly out of order
    /// (server clock vs. transaction commit) would otherwise be skipped for good.
    static let cursorOverlap: TimeInterval = 60

    private static let logger = Logger(subsystem: "Cristian.DebtsBook", category: "sync")

    static let pushOrder = ["friends", "expense_groups", "budget_labels", "budgets", "personal_expenses", "personal_activities"]
    static let sharedExpenseGroupsTable = "shared_expense_groups"

    func sync() async throws {
        try await push()
        try await pull()
    }

    // MARK: Cursor

    private func cursorKey(_ table: String) -> String {
        "syncCursor.\(ownerID.uuidString).\(table)"
    }

    func cursor(for table: String) -> Date? {
        defaults.object(forKey: cursorKey(table)) as? Date
    }

    private func setCursor(_ date: Date, for table: String) {
        defaults.set(date, forKey: cursorKey(table))
    }

    /// Recorded only after a successful upload of the table, never by a pull: a pull that ran
    /// after a failed first upload must not make old local rows look already synced.
    private func initialUploadKey(_ table: String) -> String {
        "syncInitialUpload.\(ownerID.uuidString).\(table)"
    }

    func hasCompletedInitialUpload(_ table: String) -> Bool {
        defaults.bool(forKey: initialUploadKey(table))
    }

    // MARK: Push

    func push() async throws {
        try await pushTombstones()
        try await pushRows(Friend.self, table: "friends") { friend in
            SyncFriendRow(id: friend.remoteID!, owner_id: ownerID, name: friend.name, icon_name: friend.iconName)
        }
        try await pushRows(ExpenseGroup.self, table: "expense_groups") { group in
            GroupRow(id: group.remoteID!, owner_id: ownerID, name: group.name, icon_name: group.iconName, color_name: group.colorName, fixed_limit: group.fixedLimit, fixed_start: group.fixedStart, currency_code: group.currencyCode, fee_percent: group.feePercent)
        }
        try await pushRows(BudgetLabel.self, table: "budget_labels") { (label: BudgetLabel) -> LabelRow? in
            guard let groupID = label.group?.remoteID else { return nil }
            return LabelRow(id: label.remoteID!, owner_id: ownerID, group_id: groupID, name: label.name, color_name: label.colorName, sort_order: label.sortOrder)
        }
        try await pushRows(Budget.self, table: "budgets") { (budget: Budget) -> BudgetRow? in
            guard let groupID = Self.reference(budget.group) else { return nil }
            return BudgetRow(id: budget.remoteID!, owner_id: ownerID, group_id: groupID, amount: budget.amount, period: budget.period.rawValue)
        }
        try await pushRows(Expense.self, table: "personal_expenses") { (expense: Expense) -> PersonalExpenseRow? in
            guard let groupID = Self.reference(expense.group), let friendID = Self.reference(expense.friend),
                  let labelID = Self.reference(expense.label) else { return nil }
            return PersonalExpenseRow(
                id: expense.remoteID!, owner_id: ownerID, group_id: groupID, friend_id: friendID,
                title: expense.title, amount: expense.amount, comment: expense.comment, date: expense.date,
                paid_by_me: expense.paidByMe, split_type: expense.splitType.rawValue,
                owed_amount: expense.splitType == .custom ? expense.customOwedAmount : nil, is_settled: expense.isSettled,
                foreign_amount: expense.foreignAmount, foreign_currency: expense.foreignCurrency,
                exchange_rate: expense.exchangeRate, fee_percent: expense.feePercent, label_id: labelID
            )
        }
        try await pushRows(Activity.self, table: "personal_activities") { (activity: Activity) -> PersonalActivityRow? in
            guard let friendID = Self.reference(activity.friend) else { return nil }
            return PersonalActivityRow(
                id: activity.remoteID!, owner_id: ownerID, friend_id: friendID, friend_name: activity.friendName,
                type: activity.type.rawValue, expense_title: activity.expenseTitle, amount: activity.amount,
                paid_by_me: activity.paidByMe, date: activity.date
            )
        }
        try await pushSharedExpenseGroups()
    }

    /// Uploads your group for shared expenses flagged `groupNeedsSync`, after groups so the
    /// group exists on the server. A row the server rejects (its expense not uploaded yet)
    /// stays flagged for the next sync.
    private func pushSharedExpenseGroups() async throws {
        let flagged = try context.fetch(FetchDescriptor<Expense>(predicate: #Predicate { $0.groupNeedsSync }))
        guard !flagged.isEmpty else { return }
        var pushed: [Expense] = []
        var rows: [SharedExpenseGroupRow] = []
        var noLongerShared: [Expense] = []
        for expense in flagged {
            // Unlinked since: its personal_expenses row carries the group instead.
            guard expense.syncTable == "expenses" else {
                noLongerShared.append(expense)
                continue
            }
            guard let expenseID = expense.remoteID, let groupID = Self.reference(expense.group),
                  let labelID = Self.reference(expense.label) else { continue }
            pushed.append(expense)
            rows.append(SharedExpenseGroupRow(owner_id: ownerID, expense_id: expenseID, group_id: groupID, label_id: labelID))
        }
        let uploaded = try await upsertSkippingRejected(pushed, rows: rows, into: Self.sharedExpenseGroupsTable)
        SyncChangeTracker.applyingSyncChanges(in: context) {
            for expense in uploaded + noLongerShared {
                expense.groupNeedsSync = false
            }
        }
    }

    /// The remoteID to send for an optional relationship: `.some(nil)` when there is none,
    /// nil when the related row has no remoteID yet (skip the row until it has one, or the
    /// server's foreign key rejects the batch).
    private static func reference(_ model: (some SyncedModel)?) -> UUID?? {
        guard let model else { return .some(nil) }
        guard let remoteID = model.remoteID else { return nil }
        return .some(remoteID)
    }

    /// Uploads this table's rows that need it: edited ones (dirty), ones never uploaded
    /// (no remoteID, e.g. created before change tracking existed, as on builds up to 1.1),
    /// and, once per owner, everything, so data from before this build reaches the server.
    private func pushRows<M: SyncedModel, Row: Encodable>(_ type: M.Type, table: String, row: (M) -> Row?) async throws {
        let uploadAll = !hasCompletedInitialUpload(table)
        let models = try context.fetch(FetchDescriptor<M>()).filter {
            $0.syncTable == table && ($0.isDirty || $0.remoteID == nil || uploadAll)
        }
        SyncChangeTracker.applyingSyncChanges(in: context) {
            for model in models where model.remoteID == nil {
                model.remoteID = UUID()
                // Stays dirty until the upload succeeds, so a failed attempt is retried.
                model.isDirty = true
            }
        }
        var pushed: [M] = []
        var rows: [Row] = []
        for model in models {
            if let built = row(model) {
                pushed.append(model)
                rows.append(built)
            }
        }
        let uploaded = try await upsertSkippingRejected(pushed, rows: rows, into: table)
        SyncChangeTracker.applyingSyncChanges(in: context) {
            for model in uploaded {
                model.isDirty = false
            }
        }
        if uploadAll {
            defaults.set(true, forKey: initialUploadKey(table))
        }
    }

    /// Uploads the batch; if the server rejects it, retries row by row so one bad row
    /// (stays dirty, logged) can't block the rest. Network errors still throw.
    private func upsertSkippingRejected<M: SyncedModel, Row: Encodable>(_ models: [M], rows: [Row], into table: String) async throws -> [M] {
        do {
            try await backend.upsert(rows, into: table)
            return models
        } catch let error as URLError {
            throw error
        } catch {
            var uploaded: [M] = []
            for (model, row) in zip(models, rows) {
                do {
                    try await backend.upsert([row], into: table)
                    uploaded.append(model)
                } catch let error as URLError {
                    throw error
                } catch {
                    Self.logger.error("Skipped a \(table, privacy: .public) row the server rejected: \(String(describing: error), privacy: .public)")
                }
            }
            return uploaded
        }
    }

    private func pushTombstones() async throws {
        let tombstones = try context.fetch(FetchDescriptor<SyncTombstone>())
        guard !tombstones.isEmpty else { return }
        let byTable = Dictionary(grouping: tombstones, by: \.table)
        for (table, group) in byTable where Self.pushOrder.contains(table) {
            try await backend.markDeleted(group.map(\.remoteID), in: table)
        }
        // Shared deletes go out straight away too, but that fails offline: send them again until
        // the server confirms (deleting a row that's already gone is fine).
        for (table, group) in byTable where SyncChangeTracker.sharedTables.contains(table) {
            try await backend.hardDelete(group.map(\.remoteID), in: table)
        }
        SyncChangeTracker.applyingSyncChanges(in: context) {
            for tombstone in tombstones {
                context.delete(tombstone)
            }
        }
    }

    // MARK: Pull

    func pull() async throws {
        let friends = try context.fetch(FetchDescriptor<Friend>())
        let friendsByID = Dictionary(friends.compactMap { f in f.remoteID.map { ($0, f) } }, uniquingKeysWith: { a, _ in a })

        try await pullRows(GroupRow.self, ExpenseGroup.self, table: "expense_groups") { row, local in
            let group = local ?? ExpenseGroup(name: row.name)
            group.name = row.name
            group.iconName = row.icon_name
            group.colorName = row.color_name
            group.fixedLimit = row.fixed_limit
            group.fixedStart = row.fixed_start
            group.currencyCode = row.currency_code
            group.feePercent = row.fee_percent
            return group
        }

        let groups = try context.fetch(FetchDescriptor<ExpenseGroup>())
        let groupsByID = Dictionary(groups.compactMap { g in g.remoteID.map { ($0, g) } }, uniquingKeysWith: { a, _ in a })

        try await pullRows(LabelRow.self, BudgetLabel.self, table: "budget_labels") { row, local in
            // A label whose budget isn't here (deleted, or not pulled) has nothing to belong to.
            guard let group = groupsByID[row.group_id] else { return nil }
            let label = local ?? BudgetLabel(name: row.name, colorName: row.color_name, group: group)
            label.name = row.name
            label.colorName = row.color_name
            label.sortOrder = row.sort_order ?? 0
            label.group = group
            return label
        }

        let labels = try context.fetch(FetchDescriptor<BudgetLabel>())
        let labelsByID = Dictionary(labels.compactMap { l in l.remoteID.map { ($0, l) } }, uniquingKeysWith: { a, _ in a })

        try await pullRows(BudgetRow.self, Budget.self, table: "budgets") { row, local in
            let period = BudgetPeriod(rawValue: row.period) ?? .week
            let budget = local ?? Budget(amount: row.amount, period: period)
            budget.amount = row.amount
            budget.period = period
            budget.group = row.group_id.flatMap { groupsByID[$0] }
            return budget
        }

        try await pullRows(PersonalExpenseRow.self, Expense.self, table: "personal_expenses") { row, local in
            let friend = row.friend_id.flatMap { friendsByID[$0] }
            // Once the friend is linked, the shared `expenses` table owns this expense.
            if friend?.linkedUserID != nil { return nil }
            let expense = local ?? Expense(title: row.title, amount: row.amount)
            expense.title = row.title
            expense.amount = row.amount
            expense.comment = row.comment
            expense.date = row.date
            expense.friend = friend
            expense.group = row.group_id.flatMap { groupsByID[$0] }
            expense.label = Self.label(row.label_id, in: expense.group, labelsByID: labelsByID)
            expense.paidByMe = row.paid_by_me
            expense.splitType = SplitType(rawValue: row.split_type) ?? .equally
            expense.customOwedAmount = expense.splitType == .custom ? row.owed_amount : nil
            expense.isSettled = row.is_settled
            expense.foreignAmount = row.foreign_amount
            expense.foreignCurrency = row.foreign_currency
            expense.exchangeRate = row.exchange_rate
            expense.feePercent = row.fee_percent
            return expense
        }

        try await pullRows(PersonalActivityRow.self, Activity.self, table: "personal_activities") { row, local in
            let friend = row.friend_id.flatMap { friendsByID[$0] }
            if friend?.linkedUserID != nil { return nil }
            let type = ActivityType(rawValue: row.type) ?? .created
            let activity = local ?? Activity(type: type, expenseTitle: row.expense_title, amount: row.amount, paidByMe: row.paid_by_me)
            activity.type = type
            activity.expenseTitle = row.expense_title
            activity.friendName = row.friend_name
            activity.amount = row.amount
            activity.paidByMe = row.paid_by_me
            activity.date = row.date
            activity.friend = friend
            return activity
        }

        try await pullSharedExpenseGroups(groupsByID: groupsByID, labelsByID: labelsByID)
    }

    /// The pulled label, only if it belongs to the expense's budget.
    private static func label(_ id: UUID?, in group: ExpenseGroup?, labelsByID: [UUID: BudgetLabel]) -> BudgetLabel? {
        guard let id, let label = labelsByID[id], let group,
              label.group?.persistentModelID == group.persistentModelID else { return nil }
        return label
    }

    /// Sets your group on shared expenses (a row at all means you decided). Fetches every row each time (one per grouped
    /// shared expense, so few): a since-cursor could pass a row whose expense hadn't been
    /// pulled yet, and nothing would fetch it again. Unpushed local picks win.
    private func pullSharedExpenseGroups(groupsByID: [UUID: ExpenseGroup], labelsByID: [UUID: BudgetLabel]) async throws {
        let rows: [SharedExpenseGroupRow] = try await backend.fetchChanged(Self.sharedExpenseGroupsTable, since: nil)
        guard !rows.isEmpty else { return }
        let shared = try context.fetch(FetchDescriptor<Expense>()).filter { $0.syncTable == "expenses" && !$0.groupNeedsSync }
        let byRemoteID = Dictionary(shared.compactMap { e in e.remoteID.map { ($0, e) } }, uniquingKeysWith: { a, _ in a })
        SyncChangeTracker.applyingSyncChanges(in: context) {
            for row in rows {
                guard let expense = byRemoteID[row.expense_id] else { continue }
                let group = row.group_id.flatMap { groupsByID[$0] }
                if expense.group?.persistentModelID != group?.persistentModelID {
                    expense.group = group
                }
                let label = Self.label(row.label_id, in: group, labelsByID: labelsByID)
                if expense.label?.persistentModelID != label?.persistentModelID {
                    expense.label = label
                }
                if !expense.groupDecided {
                    expense.groupDecided = true
                }
            }
        }
    }

    /// Applies changed rows: tombstones delete, rows with unpushed local edits are left for
    /// the next push (local wins), everything else is inserted or updated by remoteID.
    /// `apply` returns nil to skip a row.
    private func pullRows<Row: OwnerRow, M: SyncedModel>(_ rowType: Row.Type, _ modelType: M.Type, table: String, apply: (Row, M?) -> M?) async throws {
        let since = cursor(for: table).map { $0.addingTimeInterval(-Self.cursorOverlap) }
        let rows: [Row] = try await backend.fetchChanged(table, since: since)
        let locals = try context.fetch(FetchDescriptor<M>())
        var byRemoteID = Dictionary(locals.compactMap { m in m.remoteID.map { ($0, m) } }, uniquingKeysWith: { a, _ in a })

        SyncChangeTracker.applyingSyncChanges(in: context) {
            for row in rows {
                let local = byRemoteID[row.id]
                if row.deleted_at != nil {
                    if let local {
                        context.delete(local)
                        byRemoteID[row.id] = nil
                    }
                    continue
                }
                if let local, local.isDirty || local.syncTable != table {
                    continue
                }
                guard let model = apply(row, local) else { continue }
                if local == nil {
                    model.remoteID = row.id
                    context.insert(model)
                    byRemoteID[row.id] = model
                }
            }
        }
        if let latest = rows.compactMap(\.updated_at).max() {
            setCursor(latest, for: table)
        } else if cursor(for: table) == nil {
            setCursor(Date(timeIntervalSince1970: 0), for: table)
        }
    }
}
