import Foundation
import SwiftData
import Supabase
import Auth

private struct RemoteExpense: Decodable {
    let id: UUID
    let title: String
    let amount: Decimal
    let is_settled: Bool
    let paid_by_user_id: UUID?
    let split_type: String
    let owed_amount: Decimal?
    let comment: String?
    let date: Date
    let shared_budget_id: UUID?
    /// Paid in another currency (migration 0026); nil from a project without the columns.
    let foreign_amount: Decimal?
    let foreign_currency: String?
    let exchange_rate: Decimal?
    let fee_percent: Decimal?
}

private struct ConnectionMembers: Decodable {
    let user_a: UUID
    let user_b: UUID?
}

private struct ExpenseUpsert: Encodable {
    let id: UUID
    let connection_id: UUID
    let title: String
    let amount: Decimal
    let is_settled: Bool
    let paid_by_user_id: UUID?
    let split_type: String
    let owed_amount: Decimal?
    let comment: String?
    let date: Date
    let shared_budget_id: UUID?
    let foreign_amount: Decimal?
    let foreign_currency: String?
    let exchange_rate: Decimal?
    let fee_percent: Decimal?

    private enum CodingKeys: String, CodingKey {
        case id, connection_id, title, amount, is_settled, paid_by_user_id, split_type, owed_amount, comment, date, shared_budget_id
        case foreign_amount, foreign_currency, exchange_rate, fee_percent
    }

    // Written out so a removed tag is sent as null (the synthesized version would leave it out
    // and the server would keep the old budget). owed_amount keeps its leave-out-when-nil behaviour.
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(connection_id, forKey: .connection_id)
        try container.encode(title, forKey: .title)
        try container.encode(amount, forKey: .amount)
        try container.encode(is_settled, forKey: .is_settled)
        try container.encodeIfPresent(paid_by_user_id, forKey: .paid_by_user_id)
        try container.encode(split_type, forKey: .split_type)
        try container.encodeIfPresent(owed_amount, forKey: .owed_amount)
        try container.encodeIfPresent(comment, forKey: .comment)
        try container.encode(date, forKey: .date)
        try container.encode(shared_budget_id, forKey: .shared_budget_id)
        try container.encode(foreign_amount, forKey: .foreign_amount)
        try container.encode(foreign_currency, forKey: .foreign_currency)
        try container.encode(exchange_rate, forKey: .exchange_rate)
        try container.encode(fee_percent, forKey: .fee_percent)
    }
}

@Observable
final class ExpenseSyncService {
    static let shared = ExpenseSyncService()

    private let client = SupabaseManager.shared.client
    var lastError: String?

    /// remoteIDs currently mid-upload via push(). Excluded from the reconcile-delete pass in
    /// pullExpenses so a pull racing a not-yet-uploaded create can't delete it out from under
    /// the in-flight push (which would then crash reading properties off the deleted model).
    private var pendingPushIDs: Set<UUID> = []
    private let pendingPushLock = NSLock()

    private init() {}

    private func markPendingPush(_ remoteID: UUID) {
        pendingPushLock.withLock { _ = pendingPushIDs.insert(remoteID) }
    }

    private func isPendingPush(_ remoteID: UUID) -> Bool {
        pendingPushLock.withLock { pendingPushIDs.contains(remoteID) }
    }

    private func clearPendingPush(_ remoteID: UUID) {
        pendingPushLock.withLock { _ = pendingPushIDs.remove(remoteID) }
    }

    func pullExpenses(into context: ModelContext, for friend: Friend) async {
        // Require linkedUserID (not just connectionID) — a pending, not-yet-accepted
        // invite has nothing to pull yet, and pulling early risks reconciling against an
        // empty result before history is ever transferred.
        guard friend.linkedUserID != nil, let connectionID = friend.connectionID else { return }
        guard let currentUserID = AuthService.shared.syncUserID else { return }
        do {
            let remoteExpenses: [RemoteExpense] = try await client
                .from("expenses")
                // All columns, so this still works against a project without owed_amount (0016) yet.
                .select()
                .eq("connection_id", value: connectionID)
                .execute()
                .value

            let existing = try context.fetch(FetchDescriptor<Expense>())
            let friendsSyncedExpenses = existing.filter {
                $0.friend?.persistentModelID == friend.persistentModelID && $0.remoteID != nil
            }
            let pendingDeletes = Set(((try? context.fetch(FetchDescriptor<SyncTombstone>())) ?? [])
                .filter { $0.table == "expenses" }
                .map(\.remoteID))
            let byRemoteID = Dictionary(uniqueKeysWithValues: friendsSyncedExpenses.compactMap { expense in
                expense.remoteID.map { ($0, expense) }
            })

            for remote in remoteExpenses {
                let paidByMe = remote.paid_by_user_id == currentUserID
                let splitType = SplitType(rawValue: remote.split_type) ?? .equally

                if let local = byRemoteID[remote.id] {
                    // A local change that hasn't reached the server yet wins; it's uploaded next.
                    if local.needsSharedPush { continue }
                    local.title = remote.title
                    local.amount = remote.amount
                    local.isSettled = remote.is_settled
                    local.paidByMe = paidByMe
                    local.splitType = splitType
                    local.customOwedAmount = splitType == .custom ? remote.owed_amount : nil
                    local.comment = remote.comment
                    local.date = remote.date
                    local.sharedBudgetID = remote.shared_budget_id
                    local.foreignAmount = remote.foreign_amount
                    local.foreignCurrency = remote.foreign_currency
                    local.exchangeRate = remote.exchange_rate
                    local.feePercent = remote.fee_percent
                } else {
                    // Deleted here, but the delete hasn't reached the server yet.
                    if pendingDeletes.contains(remote.id) { continue }
                    let expense = Expense(
                        title: remote.title,
                        amount: remote.amount,
                        friend: friend,
                        paidByMe: paidByMe,
                        splitType: splitType,
                        date: remote.date,
                        comment: remote.comment
                    )
                    expense.remoteID = remote.id
                    expense.isSettled = remote.is_settled
                    expense.customOwedAmount = splitType == .custom ? remote.owed_amount : nil
                    expense.sharedBudgetID = remote.shared_budget_id
                    expense.foreignAmount = remote.foreign_amount
                    expense.foreignCurrency = remote.foreign_currency
                    expense.exchangeRate = remote.exchange_rate
                    expense.feePercent = remote.fee_percent
                    context.insert(expense)
                }
            }

            // Server is authoritative for synced expenses: anything previously synced for
            // this friend that's no longer in the fresh fetch was deleted (or belongs to a
            // now-dead connection) and should disappear locally too.
            let remoteIDs = Set(remoteExpenses.map { $0.id })
            for expense in friendsSyncedExpenses {
                let expenseRemoteID = expense.remoteID!
                if !remoteIDs.contains(expenseRemoteID) && !isPendingPush(expenseRemoteID) && !expense.needsSharedPush {
                    context.delete(expense)
                }
            }

            friend.lastSyncedAt = Date()
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// Resolves the other member of a connection directly from the `connections` table —
    /// the single source of truth for who's actually in it — rather than trusting a
    /// locally-cached `linkedUserID` that can go stale (e.g. before the invite is redeemed,
    /// or if a prior sync bug left it wrong). Returns nil if the connection has no second
    /// member yet (not redeemed).
    func resolveOtherMember(of connectionID: UUID, excluding currentUserID: UUID) async -> UUID? {
        do {
            let members: ConnectionMembers = try await client
                .from("connections")
                .select("user_a, user_b")
                .eq("id", value: connectionID)
                .single()
                .execute()
                .value
            return members.user_a == currentUserID ? members.user_b : members.user_a
        } catch {
            return nil
        }
    }

    func push(expense: Expense) async {
        // Require linkedUserID (not just connectionID) — while the invite is still
        // pending, the friend's real ID doesn't exist anywhere yet, so any "friend paid"
        // expense would resolve to an unknown payer. Wait until accepted; pullFriends
        // pushes everything in one go the moment that happens.
        guard expense.friend?.linkedUserID != nil else { return }
        guard let connectionID = expense.friend?.connectionID else { return }
        guard let currentUserID = AuthService.shared.syncUserID else { return }
        let remoteID = expense.remoteID ?? UUID()
        expense.remoteID = remoteID
        markPendingPush(remoteID)
        defer { clearPendingPush(remoteID) }
        // Cleared only once the server confirms, so a failed upload is retried by the next sync.
        expense.needsSharedPush = true
        guard let paidByUserID = expense.paidByMe ? currentUserID : await resolveOtherMember(of: connectionID, excluding: currentUserID) else {
            lastError = "Couldn't reach the server."
            return
        }
        let upsert = ExpenseUpsert(
            id: remoteID,
            connection_id: connectionID,
            title: expense.title,
            amount: expense.amount,
            is_settled: expense.isSettled,
            paid_by_user_id: paidByUserID,
            split_type: expense.splitType.rawValue,
            owed_amount: expense.splitType == .custom ? expense.customOwedAmount : nil,
            comment: expense.comment,
            date: expense.date,
            shared_budget_id: expense.sharedBudgetID,
            foreign_amount: expense.foreignAmount,
            foreign_currency: expense.foreignCurrency,
            exchange_rate: expense.exchangeRate,
            fee_percent: expense.feePercent
        )
        do {
            try await client.from("expenses").upsert(upsert).execute()
            // The expense can be deleted while the upload is in flight.
            if expense.modelContext != nil && !expense.isDeleted {
                expense.needsSharedPush = false
            }
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// Retries this friend's uploads that never got confirmed.
    func pushPending(in context: ModelContext, for friend: Friend) async {
        let pending = ((try? context.fetch(FetchDescriptor<Expense>(predicate: #Predicate { $0.needsSharedPush }))) ?? [])
            .filter { $0.friend?.persistentModelID == friend.persistentModelID }
        for expense in pending {
            await push(expense: expense)
        }
    }

    func pushAll(for friend: Friend, expenses: [Expense]) async {
        for expense in expenses where expense.friend?.persistentModelID == friend.persistentModelID {
            await push(expense: expense)
        }
    }

    func delete(expense: Expense) async {
        guard let remoteID = expense.remoteID else { return }
        await delete(remoteID: remoteID)
    }

    func delete(remoteID: UUID) async {
        do {
            try await client.from("expenses").delete().eq("id", value: remoteID).execute()
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }
}
